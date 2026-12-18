# Multi-stage build for ResortsLite (Java 8 / Spring Boot 2.7.x / Maven)
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Pull dependencies first to cache the layer, then build the fat jar
COPY pom.xml .
RUN mvn dependency:go-offline -B
COPY src ./src
RUN mvn clean package -DskipTests -B

FROM eclipse-temurin:8-jdk
WORKDIR /app

ENV TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"

# Non-root runtime user; report/backup directories a writable default for the app
RUN addgroup --system --gid 1001 appgroup \
    && adduser --system --uid 1001 --gid appgroup --shell /bin/bash appuser \
    && mkdir -p /app/reports /app/backups \
    && chown -R appuser:appgroup /app/reports /app/backups \
    && chown appuser:appgroup /app

COPY --from=builder /workspace/target/*.jar app.jar

USER appuser
EXPOSE 8080

ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar"]
