FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

# 1. Configura locale pt_BR.UTF-8 e dependências básicas + fontes MS
RUN apt-get update && apt-get install -y \
    locales \
    && locale-gen "pt_BR.UTF-8" \
    && dpkg-reconfigure --frontend=noninteractive locales \
    && apt-get install -y \
    coreutils wget curl jq apt-utils gnupg2 software-properties-common file libfreetype6 ntp ttf-mscorefonts-installer fontconfig \
    && fc-cache -fv \
    && chmod -R 777 /usr/share/fonts/truetype/msttcorefonts \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# 2. Instala Amazon Corretto 17 LTS (Java)
RUN wget -O - https://corretto.aws | gpg --dearmor -o /usr/share/keyrings/corretto-keyring.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/corretto-keyring.gpg] https://corretto.aws stable main" | tee /etc/apt/sources.list.d/corretto.list \
    && apt-get update \
    && apt-get install -y java-17-amazon-corretto-jdk \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# 3. Instala utilitários de sistema e postgresql-client
RUN sed -i 's/# deb/deb/g' /etc/apt/sources.list \
    && apt-get update \
    && apt-get install --no-install-recommends -y \
    dbus systemd systemd-cron rsyslog iproute2 python-is-python3 python3 python3-apt sudo bash ca-certificates postgresql-client \
    && apt-get clean \
    && rm -rf /usr/share/doc/* /usr/share/man/* /var/lib/apt/lists/* /tmp/* /var/tmp/*

# 4. Mocks de systemd exigidos pelo instalador Linux do e-SUS PEC
RUN mv /bin/ps /bin/ps.original \
    && printf '#!/bin/sh\nif [ "$1" = "--no-headers" ] && [ "$2" = "-o" ] && [ "$3" = "comm" ] && [ "$4" = "1" ]; then\n    echo "systemd (simulated: ps $@)"\nelse\n    /bin/ps.original "$@"\nfi\n' > /bin/ps \
    && chmod +x /bin/ps

RUN mv /usr/bin/file /usr/bin/file.original \
    && printf '#!/bin/sh\nif [ "$1" = "-L" ] && [ "$2" = "/sbin/init" ]; then\n    echo "/sbin/init: ELF 64-bit LSB executable, x86-64, systemd"\nelse\n    /usr/bin/file.original "$@"\nfi\n' > /usr/bin/file \
    && chmod +x /usr/bin/file

RUN printf '#!/bin/sh\ncase "$1" in\n  start|stop|restart|status) exit 0 ;;\n  *) exit 0 ;;\nesac\n' > /bin/systemctl \
    && chmod +x /bin/systemctl

# 5. Configura Timezone
ARG TZ=America/Sao_Paulo
ENV TZ=${TZ}
RUN apt-get update && apt-get install -y tzdata \
    && ln -snf /usr/share/zoneinfo/${TZ} /etc/localtime \
    && echo ${TZ} > /etc/timezone \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# 6. Prepara diretórios e copia os scripts do repositório
RUN mkdir -p /opt/e-SUS/webserver/chaves /backups /var/www/html
WORKDIR /var/www/html

COPY ./scripts/ ./scripts/
RUN chmod +x ./scripts/*.sh

# 7. Baixa o JAR do PEC (usa JAR_URL se informado nas variáveis do Railway, senão usa o script do repo)
ARG JAR_URL=""
ENV JAR_FILENAME="esus-pec.jar"
RUN if [ -n "$JAR_URL" ]; then \
        echo "Baixando PEC da URL informada: $JAR_URL" && \
        wget -O ${JAR_FILENAME} "$JAR_URL"; \
    else \
        echo "Buscando última versão do PEC..." && \
        ./scripts/get-latest-pec-release.sh && \
        mv eSUS-*Linux64.jar ${JAR_FILENAME}; \
    fi

# 8. Copia arquivos auxiliares e backups opcionais sem quebrar o build
COPY ./scripts/install.sh ./install.sh
COPY Dockerfile *.sq[l] *.backu[p] /backups/
RUN rm -f /backups/Dockerfile

COPY scripts/entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 8080 8443

ENTRYPOINT ["/entrypoint.sh"]
