package com.core360.core360
import org.junit.Assert.assertEquals
import org.junit.Test
class WidgetUrisTest {
    @Test fun encodesParametersAndKeepsActionIdentity() {
        assertEquals("core360://water-add?ml=250", WidgetUris.build("water-add", mapOf("ml" to "250")))
        assertEquals("core360://habit-check?id=a%26b&date=2026-11-30", WidgetUris.build("habit-check", linkedMapOf("id" to "a&b", "date" to "2026-11-30")))
        assertEquals("core360://water-undo", WidgetUris.build("water-undo"))
    }
    @Test(expected = IllegalArgumentException::class) fun rejectsInjectedAction() { WidgetUris.build("water-add?ml=999") }
}
