FROM registry.access.redhat.com/ubi9/openjdk-21:latest AS build
WORKDIR /build
USER root
COPY pom.xml .
COPY src ./src
RUN mvn -B clean install

FROM registry.access.redhat.com/ubi9/openjdk-21-runtime:latest
EXPOSE 8080
COPY --from=build /build/target/hello-spring-claude.jar hello-spring-claude.jar
ENTRYPOINT ["java", "-jar", "hello-spring-claude.jar"]