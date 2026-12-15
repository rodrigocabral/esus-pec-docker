FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y \
    locales \
    && locale-gen "pt_BR.UTF-8" \
    && dpkg-reconfigure --frontend=noninteractive locales \
    && apt-get install -y \
    coreutils wget curl jq apt-utils gnupg2 software-properties-common file libfreetype6 ntp ttf-mscorefonts-installer fontconfig

RUN fc-cache -fv && chmod -R 777 /usr/share/fonts/truetype/msttcorefonts

# Instalando Amazon Corretto 17 LTS
RUN wget -O - https://apt.corretto.aws/corretto.key | gpg --dearmor -o /usr/share/keyrings/corretto-keyring.gpg && \
    echo "deb [signed-by=/usr/share/keyrings/corretto-keyring.gpg] https://apt.corretto.aws stable main" | tee /etc/apt/sources.list.d/corretto.list && \
    apt-get update && apt-get install -y java-17-amazon-corretto-jdk

RUN sed -i 's/# deb/deb/g' /etc/apt/sources.list && \
    apt-get update && \
    apt-get install --no-install-recommends -y \
    dbus systemd systemd-cron rsyslog iproute2 python-is-python3 python3 python3-apt sudo bash ca-certificates postgresql-client && \
    apt-get clean && \
    rm -rf /usr/share/doc/* /usr/share/man/* /var/lib/apt/lists/* /tmp/* /var/tmp/*

# Mocks de systemd exigidos pelo instalador Linux do PEC
RUN mv /bin/ps /bin/ps.original && \
    printf '#!/bin/sh\nif [ "$1" = "--no-headers" ] && [ "$2" = "-o" ] && [ "$3" = "comm" ] && [ "$4" = "1" ]; then\n    echo "systemd (simulated: ps $@)"\nelse\n    /bin/ps.original "$@"\nfi\n' > /bin/ps && \
    chmod +x /bin/ps

RUN mv /usr/bin/file /usr/bin/file.original && \
    printf '#!/bin/sh\nif [ "$1" = "-L" ] && [ "$2" = "/sbin/init" ]; then\n    echo "/sbin/init: ELF 64-bit LSB executable, x86-64, systemd"\nelse\n    /usr/bin/file.original "$@"\nfi\n' > /usr/bin/file && \
    chmod +x /usr/bin/file

RUN printf '#!/bin/sh\ncase "$1" in\n  start|stop|restart|status) exit 0 ;;\n  *) exit 0 ;;\nesac\n' > /bin/systemctl && \
    chmod +x /bin/systemctl

ARG TZ=America/Sao_Paulo
ENV TZ=${TZ}
RUN apt-get update && apt-get install -y tzdata \
    && ln -snf /usr/share/zoneinfo/${TZ} /etc/localtime \
    && echo ${TZ} > /etc/timezone \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /opt/e-SUS/webserver/chaves /backups /var/www/html
WORKDIR /var/www/html

# Baixa automaticamente o JAR mais recente do PEC se JAR_URL não for informado
ARG JAR_URL=""
ENV JAR_FILENAME="esus-pec.jar"
RUN if [ -n "$JAR_URL" ]; then \
        wget -O ${JAR_FILENAME} "$JAR_URL"; \
    else \
        LATEST_URL=$(curl -sL "https://saude.gov.br" | grep -oE 'https://[^"]+Linux64\.jar' | head -n 1) && \
        wget -O ${JAR_FILENAME} "$LATEST_URL"; \
    fi

COPY ./scripts/install.sh ./install.sh
COPY *.sql /backups/ 2>/dev/null || true
COPY *.backup /backups/ 2>/dev/null || true

COPY scripts/entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
