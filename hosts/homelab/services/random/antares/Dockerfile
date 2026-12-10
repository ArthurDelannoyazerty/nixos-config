FROM ghcr.io/linuxserver/baseimage-selkies:debiantrixie

ARG ANTARES_VERSION
ARG ANTARES_JAR_URL=""

ENV TITLE="Antares"

RUN apt-get update && \
    apt-get install -y --no-install-recommends curl ca-certificates openjdk-25-jre && \
    JAR_URL="${ANTARES_JAR_URL}" && \
    if [ -z "$JAR_URL" ]; then \
      JAR_URL="$(curl -fsSL https://www.antarescircuit.io/quick-start/ \
        | grep -ioE 'href="[^"]+\.jar"' \
        | sed 's/^href="//i; s/"$//' \
        | head -n 1)"; \
      case "$JAR_URL" in \
        /*) JAR_URL="https://www.antarescircuit.io${JAR_URL}" ;; \
      esac; \
    fi && \
    echo "Downloading Antares from: ${JAR_URL}" && \
    test -n "$JAR_URL" && \
    curl -fsSL "$JAR_URL" -o /opt/antares/antares.jar --create-dirs && \
    apt-get purge -y --auto-remove curl && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /var/tmp/* /tmp/*

RUN mkdir -p /defaults && \
    printf '#!/bin/bash\nexec java -jar /opt/antares/antares.jar\n' > /defaults/autostart && \
    chmod +x /defaults/autostart

EXPOSE 3000
VOLUME /config