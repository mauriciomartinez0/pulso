# ADR-0003: Backend in Java with Spring Boot + PostgreSQL + Redis

Status: accepted (user decision, 2026-11-28)

**Decision.** Java 21, Spring Boot 3, Maven. Mapping of the required middlewares:
- Auth/authorization: Spring Security as an OAuth2 resource server validating our own JWTs; every repository query
  is scoped by the authenticated `userId`.
- Validation: Jakarta Bean Validation on request DTOs; errors as RFC 9457 `ProblemDetail` from a `@RestControllerAdvice`.
- Rate limiting: Bucket4j backed by Redis, per user and per IP.
- Logging: structured JSON (Logback + logstash encoder) with a request-ID filter (MDC); amounts, message text and
  tokens are never logged (DTOs annotated, plus a test that greps logs).
- Security headers/CORS/body size: Spring Security headers, CORS config, `server.tomcat.max-swallow-size` and
  `spring.servlet.multipart` / request size limits.
- Idempotency-Key on transaction POSTs: filter + Redis (24 h TTL), replays the stored response.
- Migrations: Flyway. API docs: springdoc-openapi (`/v1/openapi.json`, Swagger UI in dev).
- Tests: JUnit 5, Spring Boot Test, Testcontainers (PostgreSQL, Redis).
**Consequence.** The parser mirror is written in Java and runs the shared `parser-spec` fixtures.
