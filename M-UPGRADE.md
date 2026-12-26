# M-Upgrade — ResortsLite (App_ftb08g / Latest_ftb08g)

## Job
- Application: App_ftb08g
- Component: Latest_ftb08g
- Stack: Java, built with Maven
- Current version: Java 1.8 (Spring Boot 2.7.18, Spring MVC 5.3.x)
- Target version: Java 25 (Spring Boot 3.5.16, Spring MVC 6.2.x)

## Analysis summary
- Total issues: 2 (critical: 1, high: 1, medium: 0, low: 0)
- Deprecated APIs found: 0
- Breaking changes: 2
- Compatibility score: 25
- Upgrade complexity: Complex (12–16 h estimated effort)
- Build tool analysis: maven, spring-boot-starter-parent 2.7.18 (managed compiler 3.10.x, surefire 2.22.2, java.version 1.8) → spring-boot-starter-parent 3.5.x, java.version 17+ (25 used), compiler 3.13+, surefire 3.x

## Analysis issues
### issue-1 — critical / framework-compatibility
- Title: Spring Boot 2.7.18 line cannot run on Java 25
- filePath: pom.xml (line 11)
- Description: Spring Boot 2.7.18 (Spring Framework 5.3.x line) is supported on Java 8 through 21 only; on Java 22+ its class readers (ASM) and the spring-boot-maven-plugin refuse the target's class files, so the application fails at start-up and its repackage fails ("ASM ClassReader failed to parse class file" / "Unsupported class file major version").
- Remediation (applied): moved spring-boot-starter-parent and the spring-boot-maven-plugin declaration to Spring Boot 3.5.x (3.5.16), raised <java.version> from 1.8 to 25, and let the new parent manage maven-compiler-plugin (3.14.1) and maven-surefire-plugin (3.5.6).

### issue-2 — high / breaking-change
- Title: javax.servlet.http.HttpSession import does not exist under the required Boot 3.x migration
- filePath: src/main/java/com/demo/resortslite/BookingController.java (line 6)
- Description: The manual import of javax.servlet.http.HttpSession only compiles against the Boot 2.7 / Java EE 8 javax.servlet API; under the required Boot 3.5 migration (Jakarta EE 9+, Tomcat 10) javax.servlet was renamed to jakarta.servlet, and the file fails to compile.
- Remediation (applied): replaced "import javax.servlet.http.HttpSession;" with "import jakarta.servlet.http.HttpSession;". No other change needed: @RestController/@RequestMapping/@GetMapping/@PostMapping stay in org.springframework.web.bind.annotation and the session.getAttribute/setAttribute calls are unchanged.

## Dependencies
### Incompatible
- org.springframework.boot:spring-boot-starter-parent 2.7.18 → 3.5.16 (Spring Framework 5.3.x cannot run on Java 22+)

### Upgradeable (CVE)
- org.apache.logging.log4j:log4j-core 2.14.1 → 2.24.3 (CVE-2021-44228, Log4Shell). 2.24.3 is the newest 2.24.x release in Maven Central (the version Boot 3.5.16 manages as well).
- commons-collections:commons-collections 3.2.1 → 3.2.2 (CVE-2015-6420, deserialization RCE). 3.2.2 is the newest 3.2.x release in Maven Central.

### Other (no change needed)
- com.h2database:h2 — managed by the Boot 2.7.18 parent at 2.1.x; the new parent (3.5.16) manages it at 2.3.232. The dependency carries no explicit version in the pom and stays as is; the parent move refreshes it.

## Transformation summary
- updatesCompleted: 5
- updatesFailed: 1
- filesModified: 4 (pom.xml, README.md, src/main/java/com/demo/resortslite/BookingController.java, M-UPGRADE.md)
- successRate: 83
- description: Migrated the ResortsLite Maven project from Java 1.8 / Spring Boot 2.7.18 to Java 25 / Spring Boot 3.5.16: parent and plugin line moved, compiler target raised to release 25, the single javax.servlet import moved to jakarta.servlet, and the two CVE-carrying pins (log4j-core 2.14.1, commons-collections 3.2.1) moved to the newest 2.24.x / 3.2.x releases on Maven Central.

## Changes made
1. pom.xml — parent spring-boot-starter-parent 2.7.18 → 3.5.16; java.version 1.8 → 25 (issues: issue-1)
   - originalCode: <version>2.7.18</version>  /  <java.version>1.8</java.version>
   - fixedCode: <version>3.5.16</version>  /  <java.version>25</java.version>
2. pom.xml — log4j-core 2.14.1 → 2.24.3, CVE-2021-44228 (issueIds: none)
   - originalCode: <version>2.14.1</version>
   - fixedCode: <version>2.24.3</version>
3. pom.xml — commons-collections 3.2.1 → 3.2.2, CVE-2015-6420 (issueIds: none)
   - originalCode: <version>3.2.1</version>
   - fixedCode: <version>3.2.2</version>
4. BookingController.java — javax.servlet.http.HttpSession → jakarta.servlet.http.HttpSession (issue: issue-2)
   - originalCode: import javax.servlet.http.HttpSession;
   - fixedCode: import jakarta.servlet.http.HttpSession;
5. README.md — documented stack table and title updated (Java 1.8→25, Spring Boot 2.7.18→3.5.16, Spring MVC 5.3.x→6.2.x) (issueIds: none)

## Changes not made
- FileWriter/getBytes() naming StandardCharsets.UTF_8 explicitly — left as is.
  - Not needed: the analysis itself states both already default to UTF-8 on Java 18+, so the on-disk CSV and the md5 of ASCII confirmation codes are byte-identical on Java 25; the recommendation is only a behaviour-preserving hardening, not an issue or a CVE.

## Files changed
- pom.xml
- README.md
- src/main/java/com/demo/resortslite/BookingController.java
- M-UPGRADE.md

## Build, tests and target
- Compiled: mvn -B -U clean test-compile -Dmaven.test.skip=false — BUILD SUCCESS (4 source files compiled with javac release 25; no tests exist in the project).
- Verified: mvn -B -fae verify — BUILD SUCCESS (maven-surefire-plugin 3.5.6 ran with no tests to run; spring-boot-maven-plugin 3.5.16 repackaged the executable jar successfully, which was the known failure point of Boot 2.7.18 on Java 25).
- Target: check_target reports "of 4 read, none is older than Java 25" (Java 25 class files).
- Not compiled or tested here: nothing — there is no test source directory and no other module; the application was not started (never run here) and its endpoints were not exercised.

## After the upgrade: postTransformationGuidelines and manual follow-up
- All javax.* imports are jakarta.* in Boot 3.x: this project had exactly one (HttpSession); deploying to anything built on Java EE 8 / javax.* would need the import migrated. Tomcat 10+ / Jetty 12+ (or the Boot embedded server) is the required target.
- spring-boot-starter-parent 3.5.16 manages maven-compiler-plugin 3.14.1 and maven-surefire-plugin 3.5.6; no explicit plugin versions are needed in the pom.
- The parent no longer manages any explicit h2 version in the pom — the runtime h2 dependency resolves to 2.3.232 under the new parent (kept at runtime scope).
- The explicit log4j-core (2.24.3) and commons-collections (3.2.2) pins remain as explicit, CVE-patched versions; the parent manages log4j2 at the same 2.24.3.
- Nothing about business logic or behavior changed; public signatures, routes, H2 in-memory configuration and the CSV/md5 data formats are all as they were.
