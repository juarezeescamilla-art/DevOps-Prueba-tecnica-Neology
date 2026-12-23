# syntax=docker/dockerfile:1.7
########## Etapa 1: compilación ##########
FROM maven:3.9.9-eclipse-temurin-17 AS build
WORKDIR /workspace
COPY pom.xml ./
# Se descargan las dependencias sin compilar ni ejecutar tests, para aprovechar la cache de Docker.
RUN --mount=type=cache,target=/root/.m2 \
    mvn --batch-mode --no-transfer-progress dependency:go-offline

COPY src ./src
# Se compila y empaqueta la aplicación, y se extraen las capas del JAR para optimizar la construcción de la imagen final.
RUN --mount=type=cache,target=/root/.m2 \
    mvn --batch-mode --no-transfer-progress package -DskipTests \
 && java -Djarmode=tools -jar target/parking-api-1.0.0.jar \
        extract --layers --launcher --destination /workspace/extracted

########## Etapa 2: ejecución ##########
FROM eclipse-temurin:17-jre-noble AS runtime

# Parches del SO, sin curl (la base lo trae; el healthcheck usa wget)
# y usuario sin privilegios.
ARG APP_UID=10001
RUN apt-get update \
 && apt-get upgrade -y --no-install-recommends \
 && apt-get purge -y --auto-remove curl \
 && rm -rf /var/lib/apt/lists/* \
 && groupadd --system --gid ${APP_UID} app \
 && useradd --system --uid ${APP_UID} --gid app --no-create-home \
        --home-dir /app --shell /usr/sbin/nologin app

WORKDIR /app

# Capas de menor a mayor frecuencia de cambio: un cambio de código solo
# reemplaza la capa "application" (unos KB) en lugar del JAR completo.
COPY --from=build --chown=root:root /workspace/extracted/dependencies/ ./
COPY --from=build --chown=root:root /workspace/extracted/spring-boot-loader/ ./
COPY --from=build --chown=root:root /workspace/extracted/snapshot-dependencies/ ./
COPY --from=build --chown=root:root /workspace/extracted/application/ ./

USER ${APP_UID}:${APP_UID}

ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75.0 -XX:+ExitOnOutOfMemoryError -Djava.io.tmpdir=/tmp" \
    SERVER_PORT=8080

EXPOSE 8080

HEALTHCHECK --interval=10s --timeout=3s --start-period=40s --retries=5 \
  CMD wget -q -O /dev/null http://127.0.0.1:8080/actuator/health/readiness || exit 1

ENTRYPOINT ["java", "org.springframework.boot.loader.launch.JarLauncher"]
