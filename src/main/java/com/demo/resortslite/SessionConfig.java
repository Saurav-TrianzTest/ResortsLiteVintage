package com.demo.resortslite;

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Configuration;
import org.springframework.session.data.redis.config.annotation.web.http.EnableRedisHttpSession;

// Externalize HTTP session state to Amazon ElastiCache for Redis (cr-java-0065).
// When ELASTICACHE_ENDPOINT is set, Spring Session externalizes sessions to Redis.
// When it is unset, this @Configuration is skipped entirely, and the app keeps its
// previous in-memory Tomcat sessions (identical to the pre-remediation behavior).
@Configuration
@ConditionalOnProperty(name = "ELASTICACHE_ENDPOINT")
@EnableRedisHttpSession
public class SessionConfig {
}
