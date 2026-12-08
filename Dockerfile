# 自製 Minecraft server image：多版本 Java（8 / 17 / 21 / 25）+ entrypoint。
# 依 Minecraft 版本在啟動時自動挑選 Java。
FROM eclipse-temurin:8-jre AS java8
FROM eclipse-temurin:17-jre AS java17
FROM eclipse-temurin:21-jre AS java21
FROM eclipse-temurin:25-jre AS java25

FROM ubuntu:24.04

RUN apt-get update \
    && apt-get install -y --no-install-recommends bash ca-certificates curl jq unzip \
    && rm -rf /var/lib/apt/lists/*

COPY --from=java8  /opt/java/openjdk /opt/java/8
COPY --from=java17 /opt/java/openjdk /opt/java/17
COPY --from=java21 /opt/java/openjdk /opt/java/21
COPY --from=java25 /opt/java/openjdk /opt/java/25

COPY defaults/ /opt/mcsv/defaults/
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh && mkdir -p /data && chmod 0777 /data

WORKDIR /data
EXPOSE 25565
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
