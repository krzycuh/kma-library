package pl.kmazurek.library.infrastructure.api.rest.controller

import org.springframework.http.ResponseEntity
import org.springframework.security.access.prepost.PreAuthorize
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController
import pl.kmazurek.library.application.service.NotificationService
import pl.kmazurek.library.infrastructure.logging.AuditLogger

/**
 * Admin: send a test notification now (to check the ntfy set-up without waiting for an event)
 */
@RestController
@RequestMapping("/api/admin/notifications")
@PreAuthorize("hasRole('ADMIN')")
class AdminNotificationController(
    private val notificationService: NotificationService,
    private val auditLogger: AuditLogger,
) {
    @PostMapping("/test")
    fun sendTest(): ResponseEntity<Map<String, Boolean>> {
        val sent =
            notificationService.notify(
                title = "KMA Library: test powiadomień",
                message = "Jeśli to czytasz, powiadomienia z aplikacji działają.",
                tags = listOf("white_check_mark"),
            )
        auditLogger.log("NOTIFICATION_TEST_SENT", details = mapOf("sent" to sent))
        return ResponseEntity.ok(mapOf("sent" to sent))
    }
}
