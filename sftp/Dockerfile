FROM docker.io/library/debian:trixie-slim

# Use Debian's OpenSSH and PAM password stack. Keep BusyBox syslogd for the auth log.
RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends openssh-server passwd busybox && \
    groupadd --system sftpusers && \
    mkdir -p /run/sshd && \
    touch /etc/default/locale && \
    rm -f /etc/ssh/ssh_host_*_key /etc/ssh/ssh_host_*_key.pub && \
    rm -rf /var/lib/apt/lists/*

COPY --chmod=0755 entrypoint.sh /entrypoint.sh
COPY --chmod=0755 account.sh /usr/local/sbin/podnest-sftp-account

# Older panels use the Alpine argument forms when managing live accounts.
RUN for command in addgroup adduser deluser delgroup; do \
        ln -s podnest-sftp-account "/usr/local/sbin/$command"; \
    done

LABEL app.podnest.sftp-account-api="1"
EXPOSE 2222
ENTRYPOINT ["/entrypoint.sh"]
