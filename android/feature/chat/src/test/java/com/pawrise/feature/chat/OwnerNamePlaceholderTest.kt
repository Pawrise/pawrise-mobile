package com.pawrise.feature.chat

import com.pawrise.feature.chat.assistant.AssistantJson
import com.pawrise.feature.chat.assistant.AssistantTurn
import com.pawrise.feature.chat.assistant.AssistantTurnRequest
import com.pawrise.feature.chat.assistant.ScriptedAssistantService
import com.pawrise.feature.chat.assistant.TurnRole
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class OwnerNamePlaceholderTest {

    @Test
    fun `l'emplacement est remplacé par le prénom`() {
        assertEquals("D'accord Alex, je comprends.", OwnerNamePlaceholder.fill("D'accord {prenom}, je comprends.", "Alex"))
        assertEquals("Bonjour Camille !", OwnerNamePlaceholder.fill("Bonjour {Prénom} !", " Camille "))
        assertEquals("Rien à remplacer.", OwnerNamePlaceholder.fill("Rien à remplacer.", "Alex"))
        // Un prénom n'est jamais lu comme un motif de remplacement.
        assertEquals("Merci $1 \\o/.", OwnerNamePlaceholder.fill("Merci {prenom}.", "$1 \\o/"))
    }

    @Test
    fun `sans prénom, l'emplacement part avec sa ponctuation`() {
        val cases = mapOf(
            "D'accord {prenom}, je comprends votre inquiétude." to "D'accord, je comprends votre inquiétude.",
            "Merci, {prenom}." to "Merci.",
            "Bonjour {prenom} ! Nala va bien." to "Bonjour ! Nala va bien.",
            "{prenom}, ne vous inquiétez pas." to "Ne vous inquiétez pas.",
            "Nala va bien. {prenom}, gardez un œil sur elle." to "Nala va bien. Gardez un œil sur elle.",
            "Bonjour { prenom }, ça va ?" to "Bonjour, ça va ?",
        )
        cases.forEach { (raw, clean) ->
            assertEquals(clean, OwnerNamePlaceholder.fill(raw, null))
            assertEquals(clean, OwnerNamePlaceholder.fill(raw, "  "))
        }
    }

    @Test
    fun `un emplacement coupé entre deux morceaux n'est jamais affiché`() {
        val stream = OwnerNamePlaceholder.Stream("Alex")
        assertEquals("D'accord ", stream.append("D'accord {pre"))
        assertEquals("D'accord Alex, je ", stream.append("nom}, je "))
        assertEquals("D'accord Alex, je comprends.", stream.append("comprends."))
        assertEquals("D'accord Alex, je comprends.", stream.finish())

        val anonymous = OwnerNamePlaceholder.Stream(null)
        assertEquals("D'accord ", anonymous.append("D'accord {"))
        assertEquals("D'accord ", anonymous.append("prenom"))
        assertEquals("D'accord, je comprends.", anonymous.append("}, je comprends."))
        assertEquals("D'accord, je comprends.", anonymous.finish())
    }

    @Test
    fun `le fil affiche le prénom, l'assistant ne reçoit que l'emplacement`() = runTest {
        val service = ScriptedAssistantService(reply = { "D'accord {prenom}, je regarde." })
        val chat = ChatConversation("p", service, CoroutineScope(UnconfinedTestDispatcher(testScheduler)), ownerFirstName = { "Alex" })
        chat.send("Il dort beaucoup")
        assertEquals("D'accord Alex, je regarde.", chat.state.value.messages.last().text)

        chat.send("Merci")
        val second = service.requests[1]
        assertTrue(second.ownerNamePlaceholder)
        assertEquals(AssistantTurn(TurnRole.Assistant, "D'accord {prenom}, je regarde."), second.history.last())
        val body = AssistantJson.encodeToString(AssistantTurnRequest.serializer(), second)
        assertTrue("\"owner_name_placeholder\":true" in body)
        assertFalse("Alex" in body)
    }

    @Test
    fun `sans prénom connu, la réponse s'affiche sans l'emplacement`() = runTest {
        val service = ScriptedAssistantService(reply = { "D'accord {prenom}, je regarde." })
        val chat = ChatConversation("p", service, CoroutineScope(UnconfinedTestDispatcher(testScheduler)))
        chat.send("Il dort beaucoup")
        assertEquals("D'accord, je regarde.", chat.state.value.messages.last().text)
    }
}
