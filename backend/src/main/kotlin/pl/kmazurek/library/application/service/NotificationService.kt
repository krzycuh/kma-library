package pl.kmazurek.library.application.service

/**
 * Port: pushes a message to the administrator (ntfy, or nothing when it is not configured).
 */
interface NotificationService {
    /**
     * Title, body (Markdown), priority 1 (min) to 5 (max), emoji tags.
     * Returns false when nothing was sent (not configured, or the push failed); never throws.
     */
    fun notify(
        title: String,
        message: String,
        priority: Int = 3,
        tags: List<String> = emptyList(),
    ): Boolean
}
