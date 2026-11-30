package com.demo.resortslite;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import software.amazon.awssdk.core.sync.RequestBody;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.PutObjectRequest;
import software.amazon.awssdk.services.s3.model.S3Exception;

import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.HashMap;
import java.util.Map;

/**
 * ReportService — generates and stores resort reports.
 *
 * cr-java-0063 remediation: All java.io.File-based persistent storage operations
 * (new File(...), File.mkdirs(), new FileWriter(...)) have been replaced with
 * Amazon S3 client calls using AWS SDK for Java v2.  The local filesystem is
 * ephemeral in cloud/container environments; S3 provides durable, scalable,
 * and highly-available object storage without host-level file system dependencies.
 */
@Service
public class ReportService {

    /**
     * cr-java-0063 / cr-java-0061: Replaced hardcoded absolute path "/var/legacy/reports/"
     * with an Amazon S3 bucket name injected via environment variable / application property.
     * Local filesystem paths are ephemeral in containers; S3 provides durable, scalable storage.
     *
     * Original violation (line 37 in source): private static final String REPORT_BASE_PATH = "/var/legacy/reports/";
     * Fix: bucket name is externalised via @Value and resolved from the environment at runtime.
     */
    @Value("${cloud.aws.s3.bucket-name:resort-reports-bucket}")
    private String s3BucketName;

    /**
     * cr-java-0063 / cr-java-0061: Replaced Windows-style absolute path "C:\\ResortBackups\\nightly\\"
     * with an S3 key prefix injected via environment variable / application property.
     *
     * Original violation (line 37 in source): private static final String BACKUP_PATH = "C:\\ResortBackups\\nightly\\";
     * Fix: backup prefix is externalised via @Value and resolved from the environment at runtime.
     */
    @Value("${cloud.aws.s3.backup-prefix:backups/nightly/}")
    private String s3BackupPrefix;

    /** AWS region resolved from environment / application property. */
    @Value("${cloud.aws.region.static:us-east-1}")
    private String awsRegion;

    /**
     * cr-java-0077 remediation: Replaced hardcoded port constant (8080) with a value
     * injected at runtime via the SERVER_PORT environment variable (or the
     * server.port application property).  In ECS / EKS / Elastic Beanstalk the
     * container runtime injects SERVER_PORT dynamically, enabling conflict-free
     * port assignment and proper cloud service-discovery integration.
     */
    @Value("${server.port:${SERVER_PORT:8080}}")
    private int serverPort;

    /**
     * Generates a monthly CSV report and uploads it to Amazon S3.
     *
     * cr-java-0063 remediation — three original java.io.File violations replaced:
     *   Occurrence 1 (line 37): new File(REPORT_BASE_PATH)
     *     → S3 object key constructed from configurable bucket + key prefix; no local File object needed.
     *   Occurrence 2 (line 39): reportDir.mkdirs()
     *     → S3 automatically creates the key hierarchy on PutObject; no directory creation required.
     *   Occurrence 3 (line 42): new FileWriter(fullPath)
     *     → CSV content is uploaded via S3Client.putObject() with RequestBody.fromString(); no FileWriter needed.
     *
     * @param month numeric or named month string (e.g. "03" or "March")
     * @param year  four-digit year string (e.g. "2024")
     * @return result map containing S3 bucket, S3 key, and status
     */
    public Map<String, Object> generateMonthlyReport(String month, String year) {
        // cr-java-0063 (Occurrence 1 & 2): Replaces new File(REPORT_BASE_PATH) + reportDir.mkdirs().
        // S3 key hierarchy is implicit — no directory object needs to be created beforehand.
        String objectKey = "reports/resort_report_" + month + "_" + year + ".csv";

        Map<String, Object> result = new HashMap<>();

        try {
            // cr-java-0063 (Occurrence 1): Replaces new File(REPORT_BASE_PATH).
            // S3Client is the cloud-native equivalent — it targets a durable, managed object store
            // rather than an ephemeral local filesystem path.
            S3Client s3Client = S3Client.builder()
                    .region(Region.of(awsRegion))
                    .build();

            // cr-java-0063 (Occurrence 3): Replaces new FileWriter(fullPath) + writer.write(...) + writer.close().
            // CSV content is assembled in-memory and uploaded atomically to S3 via PutObject,
            // eliminating any dependency on the host filesystem.
            String csvContent = "BookingID,GuestName,RoomType,CheckIn,CheckOut,Amount\n"
                    + "BK-001,John Smith,SUITE,2024-03-01,2024-03-05,1750.00\n"
                    + "BK-002,Jane Doe,DELUXE,2024-03-03,2024-03-07,960.00\n";

            // cr-java-0063 (Occurrence 2): Replaces reportDir.mkdirs().
            // S3 does not require explicit directory/prefix creation; the key hierarchy is
            // created implicitly when the object is stored.
            PutObjectRequest putObjectRequest = PutObjectRequest.builder()
                    .bucket(s3BucketName)
                    .key(objectKey)
                    .contentType("text/csv")
                    .build();

            s3Client.putObject(putObjectRequest, RequestBody.fromString(csvContent));

            result.put("status", "generated");
            result.put("s3Bucket", s3BucketName);
            result.put("s3Key", objectKey);
            result.put("serverPort", serverPort);

        } catch (S3Exception e) {
            result.put("status", "error");
            result.put("message", e.awsErrorDetails().errorMessage());
        }

        return result;
    }

    // VIOLATION [Code Sustainability / Medium]: No JavaDoc or method documentation.
    // Missing documentation is flagged across all public methods in the codebase.
    // This increases onboarding time and transformation risk for automated tools.
    public String buildReportDownloadUrl(String reportName) { // doc-missing-001
        // VIOLATION cr-java-0088 [Cloud Compatibility / Mandatory]: Plain HTTP URL
        // hardcoded for report download. Cloud security standards enforce HTTPS.
        return "http://reports.resorts-internal.com:8080/download/" + reportName; // cr-java-0088
    }

    /**
     * Returns system information including S3 storage references.
     *
     * cr-java-0063: Replaced local REPORT_BASE_PATH and BACKUP_PATH filesystem references
     * with S3 bucket/prefix references — no local filesystem dependency remains.
     *
     * @return map of system info key-value pairs
     */
    public Map<String, Object> getSystemInfo() { // doc-missing-001
        // cr-java-0111 remediation: Replaced java.util.Date + SimpleDateFormat with java.time API.
        // Instant.now() captures the current moment in UTC, eliminating timezone ambiguity
        // across distributed cloud environments and container replicas.
        String timestamp = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss")
                .withZone(ZoneOffset.UTC)
                .format(Instant.now());
        Map<String, Object> info = new HashMap<>();
        // cr-java-0063: Replaced local REPORT_BASE_PATH and BACKUP_PATH
        // with S3 bucket/prefix references — no local filesystem dependency remains.
        info.put("s3BucketName", s3BucketName);
        info.put("s3BackupPrefix", s3BackupPrefix);
        info.put("serverPort", serverPort);
        info.put("generatedAt", timestamp);
        return info;
    }
}
