package com.core360.core360

import java.security.MessageDigest

/** Full paths never cross the platform channel. Hash the parent to distinguish same-name folders. */
internal fun musicFolder(api: Int, relativePath: String?, data: String?): Pair<String, String> {
    val parent = if (api >= 29) relativePath.orEmpty().trimEnd('/')
        else data.orEmpty().substringBeforeLast('/', "")
    if (parent.isBlank()) return "" to ""
    val id = MessageDigest.getInstance("SHA-256").digest(parent.toByteArray(Charsets.UTF_8))
        .joinToString("") { "%02x".format(it) }
    return id to parent.substringAfterLast('/')
}
