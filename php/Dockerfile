# PHP_VERSION is the primary matrix variable; GH Actions drives 8.2 – 8.5
ARG PHP_VERSION=8.2

# ─────────────────────────────────────────────────────────────────────────────
# Stage 1 – Builder
# Compiles all extensions against the matching PHP version.
# Nothing from this stage lands in the final image.
# ─────────────────────────────────────────────────────────────────────────────
FROM docker.io/library/php:${PHP_VERSION}-fpm-alpine AS builder

# Re-declare so the value is available inside this stage
ARG PHP_VERSION

# ── Build-time system dependencies ───────────────────────────────────────────
RUN apk add --no-cache \
    autoconf          \
    build-base        \
    curl-dev          \
    freetype-dev      \
    gettext-dev       \
    icu-dev           \
    imagemagick-dev   \
    libjpeg-turbo-dev \
    libmemcached-dev \
    libssh2-dev       \
    libpng-dev        \
    libpq-dev         \
    libsodium-dev     \
    libwebp-dev       \
    libxml2-dev       \
    libxslt-dev       \
    yaml-dev          \
    libzip-dev        \
    libtool           \
    linux-headers     \
    oniguruma-dev     \
    openssl-dev       \
    tidyhtml-dev      \
    util-linux-dev    \
    zlib-dev

# ── Core extensions (from PHP source tree) ───────────────────────────────────
# sodium is compiled into the PHP binary in 8.x – do not list here
RUN case "$(php -r 'echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION;')" in \
    8.2|8.3) docker-php-ext-configure ftp --with-openssl-dir ;; \
    *) docker-php-ext-configure ftp --with-ftp-ssl ;; \
    esac && \
    docker-php-ext-configure gd \
    --with-freetype \
    --with-jpeg     \
    --with-webp  && \
    docker-php-ext-install -j"$(nproc)" \
    bcmath    \
    calendar  \
    exif      \
    ftp       \
    gd        \
    gettext   \
    intl      \
    mysqli    \
    pcntl     \
    pdo_mysql \
    pdo_pgsql \
    pgsql     \
    shmop     \
    soap      \
    sockets   \
    tidy      \
    xsl       \
    zip && \
    if ! php -r 'exit(extension_loaded("mbstring") ? 0 : 1);'; then \
    docker-php-ext-install -j"$(nproc)" mbstring; \
    fi

# ── External extensions ──────────────────────────────────────────────────────
# PIE resolves the latest stable compatible release unless explicitly pinned.
# igbinary + msgpack must be installed before redis and memcached.
COPY --from=ghcr.io/php/pie:bin /pie /usr/local/bin/pie

ARG BUILD_DATE
ARG EXTENSION_REFRESH

RUN set -eu; \
    imagick="imagick/imagick"; \
    yaml="pecl/yaml"; \
    memcached="php-memcached/php-memcached"; \
    if [ "$(php -r 'echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION;')" = "8.6" ]; then \
    imagick="imagick/imagick:dev-master#6e058f221ce6e51173608b99da6e47e45b621934"; \
    yaml="pecl/yaml:dev-php7#a77fb491dd4614290db8e56e87bd3b03b3e8fd01"; \
    memcached="php-memcached/php-memcached:dev-master#f9c47538335df2040a0c2fc2a838ca65e59084fa"; \
    fi; \
    for extension in \
    "igbinary/igbinary:dev-master#37e35736ac9deb303142b8eda957911a9336769a" \
    "msgpack/msgpack-php" \
    "apcu/apcu" \
    "${imagick}" \
    "pecl/uuid" \
    "${yaml}" \
    "pecl/ssh2" \
    "pecl/timezonedb"; do \
    pie install --no-cache --no-interaction "${extension}"; \
    done; \
    pie install --no-cache --no-interaction phpredis/phpredis \
    --enable-redis-igbinary \
    --enable-redis-msgpack; \
    pie install --no-cache --no-interaction --skip-enable-extension "${memcached}" \
    --enable-memcached-igbinary \
    --enable-memcached-msgpack \
    --enable-memcached-json \
    --enable-memcached-sasl; \
    docker-php-ext-enable --ini-name docker-php-ext-zz-memcached.ini memcached

# ─────────────────────────────────────────────────────────────────────────────
# Stage 2 – Runtime
# Fresh copy of the matching PHP-FPM Alpine image; no build toolchain.
# www-data (UID 82 / GID 82) is pre-created in the official PHP Alpine images.
# FPM master runs as root, worker pool drops to www-data via www.conf.
# ─────────────────────────────────────────────────────────────────────────────
ARG PHP_VERSION=8.2
FROM docker.io/library/php:${PHP_VERSION}-fpm-alpine

# ── OCI labels (injected by GH Actions at build time) ────────────────────────
ARG PHP_VERSION
ARG BUILD_DATE
ARG VCS_REF
LABEL org.opencontainers.image.created="${BUILD_DATE}"                  \
    org.opencontainers.image.revision="${VCS_REF}"                    \
    org.opencontainers.image.source="https://github.com/kpirnie/infra-build" \
    org.opencontainers.image.description="PHP ${PHP_VERSION}-FPM · apcu · bcmath · calendar · exif · ftp · gd · gettext · igbinary · imagick · intl · mbstring · memcached · msgpack · mysqli · opcache · pcntl · pdo_mysql · pdo_pgsql · pgsql · redis · shmop · soap · sockets · sodium · ssh2 · tidy · timezonedb · uuid · xsl · yaml · zip · WP-CLI · Composer"

# ── Runtime-only system dependencies ─────────────────────────────────────────
RUN apk add --no-cache \
    ca-certificates \
    freetype        \
    gettext-libs    \
    icu-libs        \
    imagemagick     \
    libjpeg-turbo   \
    libmemcached-libs \
    libssh2          \
    libpng          \
    libpq           \
    libsodium       \
    libwebp         \
    msmtp           \
    oniguruma       \
    libxslt         \
    libzip          \
    yaml            \
    tidyhtml        \
    util-linux      \
    zlib

# ── Copy compiled extensions + conf.d ini snippets from builder ───────────────
COPY --from=builder /usr/local/lib/php/extensions /usr/local/lib/php/extensions
COPY --from=builder /usr/local/etc/php/conf.d     /usr/local/etc/php/conf.d

# ── WP-CLI (verified via upstream sha512 checksum) ───────────────────────────
RUN curl -fsSL \
    https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar \
    -o /tmp/wp-cli.phar && \
    curl -fsSL \
    https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar.sha512 \
    -o /tmp/wp-cli.phar.sha512 && \
    echo "$(cat /tmp/wp-cli.phar.sha512)  /tmp/wp-cli.phar" | sha512sum -c - && \
    install -m 0755 /tmp/wp-cli.phar /usr/local/bin/wp && \
    rm /tmp/wp-cli.phar /tmp/wp-cli.phar.sha512

# ── Composer (verified via upstream installer.sig sha384 checksum) ────────────
RUN set -e && \
    EXPECTED_SIG=$(curl -fsSL https://composer.github.io/installer.sig) && \
    curl -fsSL https://getcomposer.org/installer -o /tmp/composer-setup.php && \
    php -r "if (hash_file('sha384', '/tmp/composer-setup.php') !== '${EXPECTED_SIG}') { fwrite(STDERR, 'Composer installer corrupt\n'); exit(1); }" && \
    php /tmp/composer-setup.php --install-dir=/usr/local/bin --filename=composer && \
    rm /tmp/composer-setup.php

# ── Overlay our minimal configs ───────────────────────────────────────────────
# php.ini overlays the base; pool config replaces www.conf from the base image.
# Anything not covered here should be volume-mounted into:
#   /usr/local/etc/php/conf.d/       (php.ini overrides)
#   /usr/local/etc/php-fpm.d/        (pool overrides)
COPY conf/php.ini  /usr/local/etc/php/php.ini
COPY conf/www.conf /usr/local/etc/php-fpm.d/www.conf

# ── Runtime directories and hardening ─────────────────────────────────────────
RUN mkdir -p /var/log/php-fpm && \
    chown -R www-data:www-data /var/log/php-fpm && \
    find / -xdev \( -perm -4000 -o -perm -2000 \) -type f 2>/dev/null | \
    xargs chmod a-s 2>/dev/null || true

# ── Expose FPM port; master listens on 9000, workers drop to www-data
EXPOSE 9000

CMD ["php-fpm"]