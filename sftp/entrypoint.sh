#!/bin/sh
set -e

# generate host keys if they don't exist
mkdir -p /etc/ssh/keys
for type in rsa ed25519; do
    key="/etc/ssh/keys/ssh_host_${type}_key"
    if [ ! -e "$key" ]; then
        (umask 077; ssh-keygen -q -t "$type" -f "$key" -N "")
    fi
    [ -s "$key" ] || exit 1
done

# Validate the whole manifest before provisioning any credentials.
manifest=/etc/sftp/users.conf
account=/usr/local/sbin/podnest-sftp-account
if [ -f "$manifest" ]; then
    snapshot=$(mktemp /run/sftp-users.XXXXXX)
    trap 'rm -f "$snapshot"' EXIT
    cat "$manifest" > "$snapshot"
    awk -F: '
        /^[[:space:]]*(#|$)/ { next }
        NF != 3 || $1 !~ /^[a-z0-9][a-z0-9_-]*$/ || length($1) > 63 ||
            $2 == "" || $2 ~ /\r/ || $3 !~ /^[1-9][0-9]*$/ ||
            $3 <= 3000 || $3 >= 4294967295 || names[$1]++ || uids[$3]++ { exit 1 }
    ' "$snapshot" || { echo "Invalid SFTP user manifest" >&2; exit 1; }

    # A stopped container can retain accounts removed since it last ran.
    awk -F: '$3 > 3000 && $3 == $4 && $6 == "/home/" $1 && $7 == "/usr/lib/openssh/sftp-server" { print $1 }' /etc/passwd |
    while IFS= read -r username; do
        if ! awk -F: -v name="$username" '"x" $1 == "x" name { found=1 } END { exit !found }' "$snapshot"; then
            "$account" remove "$username"
        fi
    done

    while IFS=: read -r username password uid || [ -n "$username" ]; do
        printf '%s\n' "$username" | grep -qE '^[[:space:]]*(#|$)' && continue
        printf '%s\n' "$password" | "$account" provision "$username" "$uid"

        # The site mount already holds its data. Fix only existing subdirectories.
        for d in html nginx php-fpm redis db; do
            path="/home/$username/$d"
            if [ -d "$path" ] && [ ! -L "$path" ] && [ ! -L "/home/$username" ]; then
                chown -hR "$uid:$uid" "$path" 2>/dev/null || true
                if [ "$d" = html ]; then
                    # Set the directory mode as its owner so no FSETID capability is needed.
                    setpriv --reuid "$uid" --regid "$uid" --clear-groups -- chmod 2775 "$path" 2>/dev/null || true
                fi
            fi
        done
    done < "$snapshot"
    rm -f "$snapshot"
    trap - EXIT
fi

# write sshd config
cat > /etc/ssh/sshd_config << EOF
ListenAddress 0.0.0.0
Port 2222
HostKey /etc/ssh/keys/ssh_host_rsa_key
HostKey /etc/ssh/keys/ssh_host_ed25519_key
PermitRootLogin no
PasswordAuthentication yes
UsePAM yes
KbdInteractiveAuthentication no
AllowGroups sftpusers
SyslogFacility AUTH
LogLevel VERBOSE
Subsystem sftp internal-sftp
MaxSessions 10
MaxStartups 10:30:100
Match Group sftpusers
    ChrootDirectory /home/%u
    ForceCommand internal-sftp
    X11Forwarding no
    AllowTcpForwarding no
EOF

# apply any additional sshd config from mounted directory
if [ -d /etc/ssh/sshd_config.d ]; then
    cat /etc/ssh/sshd_config.d/*.conf >> /etc/ssh/sshd_config 2>/dev/null || true
fi

# send sshd's auth log to the mounted /var/log/messages so fail2ban can read it
busybox syslogd -O /var/log/messages

# echo the same log to the container's stdout so podman logs still shows it
tail -n 0 -F /var/log/messages &

/usr/sbin/sshd -t
exec /usr/sbin/sshd -D
