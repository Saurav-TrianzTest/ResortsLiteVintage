package com.demo.resortslite;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.data.redis.core.RedisTemplate;
import org.springframework.web.bind.annotation.*;

import org.springframework.session.Session;
import org.springframework.session.SessionRepository;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;

/**
 * BookingController — cloud-native, stateless REST controller.
 *
 * cr-java-0065 remediation: All HTTP session state has been migrated from
 * in-process HttpSession to Amazon ElastiCache for Redis via Spring Session.
 * Spring Session transparently stores and retrieves session attributes in Redis,
 * so every application instance in the Auto Scaling group shares the same
 * session store. AWS ALB can route requests to any instance without sticky
 * sessions, and session data survives instance termination or scale-in events.
 *
 * cr-java-0067 remediation: The unbounded in-memory HashMap cache (bookingCache)
 * has been replaced with Amazon ElastiCache for Redis via Spring Data Redis
 * (RedisTemplate). Each cache entry is stored with a configurable TTL
 * (default: 30 minutes, controlled by BOOKING_CACHE_TTL_MINUTES env var).
 * This eliminates unbounded heap growth, ensures cache entries expire
 * automatically, and makes cached data visible to every instance in the
 * Auto Scaling group — preventing stale-data inconsistencies across pods/instances.
 *
 * Configuration required (application.properties / environment variables):
 *   spring.session.store-type=redis
 *   spring.redis.host=${REDIS_HOST:localhost}
 *   spring.redis.port=${REDIS_PORT:6379}
 *   spring.session.redis.namespace=spring:session
 *   app.booking.cache.ttl-minutes=${BOOKING_CACHE_TTL_MINUTES:30}
 */
@RestController
@RequestMapping("/api/bookings")
public class BookingController {

    @Autowired
    private BookingService bookingService;

    // cr-java-0065: SessionRepository<? extends Session> is injected by Spring Session.
    // The concrete implementation is RedisIndexedSessionRepository when
    // spring-session-data-redis is on the classpath and
    // spring.session.store-type=redis is set, ensuring all session data is
    // stored in Amazon ElastiCache for Redis rather than in-process JVM memory.
    @Autowired
    private SessionRepository<? extends Session> sessionRepository;

    // cr-java-0067 remediation: RedisTemplate replaces the unbounded static HashMap.
    // Spring Boot auto-configures RedisTemplate when spring-boot-starter-data-redis
    // is on the classpath and spring.redis.host / spring.redis.port are set.
    // All booking cache entries are stored in Amazon ElastiCache for Redis with a
    // TTL so that memory is bounded and entries are automatically evicted.
    @Autowired
    private RedisTemplate<String, Object> redisTemplate;

    // cr-java-0067 remediation: TTL for booking cache entries, injected from the
    // BOOKING_CACHE_TTL_MINUTES environment variable (default: 30 minutes).
    // Set this variable in the ECS task definition, EKS ConfigMap, or Elastic
    // Beanstalk environment properties to tune cache lifetime without redeployment.
    @Value("${app.booking.cache.ttl-minutes:30}")
    private long bookingCacheTtlMinutes;

    // cr-java-0067 remediation: Redis key prefix for booking cache entries.
    // Namespacing prevents collisions with session keys and other Redis data.
    private static final String BOOKING_CACHE_KEY_PREFIX = "booking:cache:";

    @PostMapping("/create")
    public Map<String, Object> createBooking(
            @RequestParam String guestName,
            @RequestParam String roomType,
            @RequestParam String checkIn,
            @RequestParam String checkOut,
            @RequestParam(required = false) String sessionId) {

        Map<String, Object> booking = bookingService.createBooking(guestName, roomType, checkIn, checkOut);

        // cr-java-0065 remediation: Session attributes are now stored in Amazon ElastiCache
        // for Redis via Spring Session's SessionRepository API. The session is created or
        // retrieved by sessionId (passed as a request parameter or header), so any instance
        // in the cluster can read the same session data from Redis. This replaces the
        // previous HttpSession.setAttribute() calls that stored state in JVM heap memory.
        Session session = (sessionId != null) ? sessionRepository.findById(sessionId) : null;
        if (session == null) {
            session = sessionRepository.createSession();
        }
        session.setAttribute("lastBooking", booking);   // cr-java-0065 fixed: stored in Redis
        session.setAttribute("guestName", guestName);   // cr-java-0065 fixed: stored in Redis
        sessionRepository.save(session);

        // cr-java-0067 remediation: Cache the booking in Amazon ElastiCache for Redis
        // with a TTL instead of storing it in the unbounded in-process HashMap.
        // The key is namespaced with BOOKING_CACHE_KEY_PREFIX to avoid collisions.
        // The TTL (bookingCacheTtlMinutes) ensures entries are automatically evicted,
        // bounding memory usage and preventing stale data across instances.
        String cacheKey = BOOKING_CACHE_KEY_PREFIX + booking.get("bookingId");
        redisTemplate.opsForValue().set(cacheKey, booking, bookingCacheTtlMinutes, TimeUnit.MINUTES);

        Map<String, Object> response = new HashMap<>();
        response.put("status", "confirmed");
        response.put("booking", booking);
        response.put("sessionId", session.getId());
        return response;
    }

    @GetMapping("/status/{bookingId}")
    public Map<String, Object> getBookingStatus(
            @PathVariable String bookingId,
            @RequestParam(required = false) String sessionId) {

        // cr-java-0065 remediation: Session attribute is now retrieved from Amazon
        // ElastiCache for Redis via Spring Session's SessionRepository API. The
        // sessionId is passed as a request parameter (or can be extracted from a
        // custom header / JWT claim). This replaces the previous
        // HttpSession.getAttribute() call that only worked on the originating instance.
        String lastGuest = null;
        if (sessionId != null) {
            Session session = sessionRepository.findById(sessionId);
            if (session != null) {
                lastGuest = session.getAttribute("guestName"); // cr-java-0065 fixed: read from Redis
            }
        }

        Map<String, Object> result = new HashMap<>();
        result.put("bookingId", bookingId);
        result.put("sessionGuest", lastGuest);
        result.put("details", bookingService.getBookingById(bookingId));
        return result;
    }

    @GetMapping("/availability")
    public Map<String, Object> checkAvailability(@RequestParam String roomType) {
        // VIOLATION cr-java-0088 [Cloud Compatibility / Mandatory]: Plain HTTP call to
        // internal inventory service. AWS ALB, WAF, and Well-Architected security review
        // enforce HTTPS. This call will be blocked or flagged in a cloud-native setup.
        String inventoryUrl = "http://inventory-service.internal:8081/rooms/available"; // cr-java-0088

        Map<String, Object> response = new HashMap<>();
        response.put("roomType", roomType);
        response.put("inventoryEndpoint", inventoryUrl);
        response.put("available", bookingService.isRoomAvailable(roomType));
        return response;
    }

    @GetMapping("/report/download")
    public Map<String, Object> downloadReport(@RequestParam String month) {
        // VIOLATION czr-java-001 [Software Portability / Mandatory]: Hardcoded absolute
        // file path. This path does not exist inside a container image. Container images
        // have their own isolated file systems — /var/legacy/reports won't be present.
        String reportPath = "/var/legacy/reports/" + month + "_bookings.pdf"; // czr-java-001

        Map<String, Object> response = new HashMap<>();
        response.put("reportPath", reportPath);
        response.put("message", bookingService.generateReport(month));
        return response;
    }
}
