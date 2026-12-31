#!/bin/sh
set -eu

fail() {
    printf '%s\n' "SFTP account: $1" >&2
    exit 1
}

# PodNest accepts numeric names, which getent can otherwise interpret as UIDs.
lookup_user() {
    awk -F: -v name="$name" '"x" $1 == "x" name { print; exit }' /etc/passwd
}

lookup_group() {
    awk -F: -v name="$group" '$1 == name { print; exit }' /etc/group
}

valid_uid() {
    case "$1" in
        ''|0*|*[!0-9]*) return 1 ;;
    esac
    [ "${#1}" -le 10 ] && [ "$1" -gt 3000 ] && [ "$1" -lt 4294967295 ]
}

group_for_uid() {
    if [ "${#name}" -le 27 ]; then
        printf 'sftp-%s\n' "$name"
    else
        # Debian group names are shorter than PodNest site names.
        printf 'sftp_uid_%s\n' "$1"
    fi
}

ensure_group() {
    record=$(lookup_group)
    if [ -z "$record" ]; then
        groupadd --gid "$uid" -- "$group"
    elif [ "$(printf '%s\n' "$record" | cut -d: -f3)" != "$uid" ]; then
        fail "existing group has an unexpected GID"
    fi
}

verify_user() {
    IFS=: read -r account _ user_uid user_gid _ user_home user_shell <<END
$account_record
END
    record=$(lookup_group)
    IFS=: read -r _ _ group_gid _ <<END
$record
END
    valid_uid "$user_uid" &&
        [ "$account" = "$name" ] && [ "$user_uid" = "$user_gid" ] &&
        [ "$group_gid" = "$user_gid" ] && [ "$user_home" = "$home" ] &&
        [ "$user_shell" = "$shell" ] || fail "existing account has an unexpected identity"
}

remove_group() {
    record=$(lookup_group)
    [ -n "$record" ] || return 0
    IFS=: read -r _ _ group_gid members <<END
$record
END
    valid_uid "$group_gid" && [ -z "$members" ] || fail "group is not a private site group"
    groupdel -- "$group"
}

# Route password updates through native yescrypt and translate legacy PodNest calls.
case "${0##*/}" in
    chpasswd)
        [ "$#" -eq 0 ] || fail "unexpected chpasswd arguments"
        exec /usr/sbin/chpasswd --crypt-method YESCRYPT
        ;;
    addgroup)
        [ "$#" -eq 3 ] && [ "$1" = -g ] || fail "unexpected legacy addgroup arguments"
        case "$3" in sftp-*) ;; *) fail "expected a private site group" ;; esac
        set -- group "${3#sftp-}" "$2"
        ;;
    adduser)
        [ "$#" -eq 10 ] && [ "$1" = -D ] && [ "$2" = -u ] && [ "$4" = -G ] &&
            [ "$5" = sftpusers ] && [ "$6" = -h ] && [ "$7" = "/home/${10}" ] &&
            [ "$8" = -s ] && [ "$9" = /usr/lib/openssh/sftp-server ] ||
            fail "unexpected legacy adduser arguments"
        set -- add "${10}" "$3"
        ;;
    deluser)
        [ "$#" -eq 1 ] || fail "unexpected legacy deluser arguments"
        set -- remove "$1"
        ;;
    delgroup)
        [ "$#" -eq 1 ] || fail "unexpected legacy delgroup arguments"
        case "$1" in sftp-*) ;; *) fail "expected a private site group" ;; esac
        set -- remove-group "${1#sftp-}"
        ;;
esac

case "${1:-}" in
    ready)
        [ "$#" -eq 1 ] && [ "$(cat /proc/1/comm)" = sshd ]
        exit $?
        ;;
    add|provision|group) [ "$#" -eq 3 ] && valid_uid "$3" || fail "invalid site UID" ;;
    remove|remove-group) [ "$#" -eq 2 ] || fail "missing site name" ;;
    *) fail "unknown account operation" ;;
esac

name=$2
case "$name" in ''|[-_]*|*[!a-z0-9_-]*) fail "invalid site name" ;; esac
[ "${#name}" -le 63 ] || fail "invalid site name"
group="sftp-$name"
home="/home/$name"
shell=/usr/lib/openssh/sftp-server
if [ "$1" = provision ]; then
    IFS= read -r password || fail "missing password"
    case "$password" in ''|*:*) fail "invalid password input" ;; esac
fi

case "$1" in
    group)
        uid=$3
        group=$(group_for_uid "$uid")
        ensure_group
        ;;
    add|provision)
        uid=$3
        group=$(group_for_uid "$uid")
        account_record=$(lookup_user)
        if [ -n "$account_record" ]; then
            verify_user
            [ "$uid" = "$user_uid" ] || fail "existing account has an unexpected UID"
            usermod --groups sftpusers -- "$name"
        else
            group_record=$(lookup_group)
            ensure_group
            if ! useradd --badname --no-create-home --no-log-init --uid "$uid" --gid "$group" \
                --groups sftpusers --home-dir "$home" --shell "$shell" -- "$name"; then
                [ -n "$group_record" ] || remove_group
                fail "could not create site account"
            fi
        fi
        if [ "$1" = provision ] && ! printf '%s:%s\n' "$name" "$password" | /usr/local/sbin/chpasswd; then
            if [ -z "$account_record" ]; then
                userdel -- "$name"
                remove_group
            fi
            fail "yescrypt password provisioning failed"
        fi
        ;;
    remove)
        account_record=$(lookup_user)
        if [ -n "$account_record" ]; then
            uid=$(printf '%s\n' "$account_record" | cut -d: -f3)
            valid_uid "$uid" || fail "existing account has an unexpected UID"
            group=$(group_for_uid "$uid")
            verify_user
            # Block new logins even if a live session prevents immediate deletion.
            usermod --lock -- "$name"
            userdel -- "$name"
        elif [ "${#name}" -gt 27 ]; then
            exit 0
        fi
        remove_group
        ;;
    remove-group)
        [ -z "$(lookup_user)" ] || fail "site account still exists"
        [ "${#name}" -gt 27 ] || remove_group
        ;;
esac
