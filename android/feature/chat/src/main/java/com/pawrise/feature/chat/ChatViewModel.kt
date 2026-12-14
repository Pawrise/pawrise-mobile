package com.pawrise.feature.chat

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.pawrise.core.auth.AuthRepository
import com.pawrise.feature.chat.assistant.AssistantConfig
import com.pawrise.feature.chat.assistant.AssistantEvent
import com.pawrise.feature.chat.assistant.AssistantException
import com.pawrise.feature.chat.assistant.AssistantResponse
import com.pawrise.feature.chat.assistant.AssistantService
import com.pawrise.feature.chat.assistant.AssistantTurn
import com.pawrise.feature.chat.assistant.AssistantTurnRequest
import com.pawrise.feature.chat.assistant.TurnRole
import dagger.hilt.android.lifecycle.HiltViewModel
import java.util.UUID
import javax.inject.Inject
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** Message du fil. Le message d'accueil n'en fait pas partie : il est purement local. */
data class ChatMessage(
    val id: String = UUID.randomUUID().toString(),
    val role: TurnRole,
    /** Texte affiché (prénom du propriétaire déjà remplacé). */
    val text: String,
    /**
     * Texte renvoyé à l'assistant dans l'historique : celui reçu, avec l'emplacement `{prenom}`,
     * pour que le prénom ne quitte jamais le téléphone.
     */
    val historyText: String = text,
    /** Réponse complète de l'assistant (urgence…) ; `null` pour un message du propriétaire. */
    val response: AssistantResponse? = null,
)

data class ChatUiState(
    val messages: List<ChatMessage> = emptyList(),
    /** Un tour est en cours : points de saisie affichés, envoi désactivé. */
    val isResponding: Boolean = false,
    /** Étape annoncée par l'assistant (« Je regarde les données du collier… »). */
    val statusText: String? = null,
    /** Erreur du dernier tour, affichée avec « Réessayer ». */
    val failure: String? = null,
) {
    /** Les suggestions ne s'affichent qu'avant le premier message. */
    val showsQuickReplies: Boolean get() = messages.isEmpty() && !isResponding && failure == null
    val canSend: Boolean get() = !isResponding
}

/**
 * Conversation avec l'assistant pour un chien : flux SSE (`status` puis `response`), erreurs et relance.
 * L'assistant ne garde rien : l'historique complet part à chaque tour.
 */
class ChatConversation(
    private val petRef: String,
    private val service: AssistantService,
    private val scope: CoroutineScope,
    /** Fil de la conversation ; un nouveau fil à chaque « Nouvelle conversation ». */
    threadId: String = UUID.randomUUID().toString(),
    /** Prénom de l'utilisateur connecté, lu au moment d'afficher une réponse ; jamais envoyé. */
    private val ownerFirstName: () -> String? = { null },
) {
    var threadId: String = threadId
        private set

    private val _state = MutableStateFlow(ChatUiState())
    val state: StateFlow<ChatUiState> = _state.asStateFlow()

    private var turn: Job? = null
    private var activeTurnId: String? = null

    /** Ajoute le message du propriétaire et lance un tour. Renvoie `false` si rien n'a été envoyé. */
    fun send(rawText: String): Boolean {
        val text = rawText.trim()
        if (text.isEmpty() || !_state.value.canSend) return false
        _state.update { it.copy(messages = it.messages + ChatMessage(role = TurnRole.Owner, text = text)) }
        startTurn(text)
        return true
    }

    /** Relance le dernier message du propriétaire resté sans réponse. */
    fun retry() {
        val last = _state.value.messages.lastOrNull()
        if (!_state.value.canSend || last?.role != TurnRole.Owner) return
        startTurn(last.text)
    }

    /** Interrompt le tour en cours (onglet quitté, changement de chien). */
    fun cancel() {
        val job = turn ?: return
        job.cancel()
        turn = null
        activeTurnId = null
        _state.update {
            it.copy(
                isResponding = false,
                statusText = null,
                failure = if (it.messages.lastOrNull()?.role == TurnRole.Owner) INTERRUPTED else it.failure,
            )
        }
    }

    /** « Nouvelle conversation » : interrompt le tour en cours, vide le fil et repart sur un nouveau fil. */
    fun reset() {
        turn?.cancel()
        turn = null
        activeTurnId = null
        threadId = UUID.randomUUID().toString()
        _state.value = ChatUiState()
    }

    private fun startTurn(userMessage: String) {
        val request = AssistantTurnRequest(
            threadId = threadId,
            turnId = UUID.randomUUID().toString(),
            petRef = petRef,
            userMessage = userMessage,
            history = history(),
            ownerNamePlaceholder = true,
        )
        _state.update { it.copy(failure = null, statusText = null, isResponding = true) }
        activeTurnId = request.turnId
        turn = scope.launch { consume(request) }
    }

    /** Historique envoyé : tours précédents uniquement (ni accueil, ni erreurs, ni message en cours). */
    private fun history(): List<AssistantTurn> {
        val previous = _state.value.messages.let { if (it.lastOrNull()?.role == TurnRole.Owner) it.dropLast(1) else it }
        return previous.map { AssistantTurn(it.role, it.historyText) }
    }

    private suspend fun consume(request: AssistantTurnRequest) {
        var received = false
        var error: String? = null
        try {
            service.streamTurn(request).collect { event ->
                if (activeTurnId != request.turnId) return@collect
                when (event) {
                    is AssistantEvent.Status -> _state.update {
                        it.copy(statusText = OwnerNamePlaceholder.fill(event.text, ownerFirstName()))
                    }
                    is AssistantEvent.Response -> {
                        received = true
                        // La réponse arrive entière (un seul événement) : l'emplacement est remplacé sur le texte final.
                        val raw = event.response.responseText
                        val message = ChatMessage(
                            role = TurnRole.Assistant,
                            text = OwnerNamePlaceholder.fill(raw, ownerFirstName()),
                            historyText = raw,
                            response = event.response,
                        )
                        _state.update { it.copy(messages = it.messages + message) }
                    }
                }
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: AssistantException) {
            error = failure.message
        } catch (_: Exception) {
            error = AssistantException.Unreachable().message
        }
        // Un tour annulé ou remplacé ne touche plus à l'état.
        if (activeTurnId != request.turnId) return
        if (error == null && !received) error = AssistantException.BadResponse().message
        _state.update { it.copy(failure = error, isResponding = false, statusText = null) }
        activeTurnId = null
        turn = null
    }

    companion object {
        const val INTERRUPTED = "La réponse a été interrompue."
    }
}

/**
 * Message d'accueil du Chat IA : salue le propriétaire par son prénom quand il est connu
 * (« Bonjour Alex 👋 Je suis Pawrise, l'assistant de Nala. … »), sinon la phrase de la maquette.
 */
fun chatGreeting(ownerFirstName: String?, petName: String): String {
    val hello = ownerFirstName?.trim()?.takeIf { it.isNotEmpty() }?.let { "Bonjour $it" } ?: "Bonjour"
    return "$hello 👋 Je suis Pawrise, l'assistant de $petName. Que souhaitez-vous consulter ?"
}

/** Conversations de la session, une par chien, conservées quand on change d'onglet. */
@HiltViewModel
class ChatViewModel @Inject constructor(
    private val service: AssistantService,
    private val config: AssistantConfig,
    authRepository: AuthRepository,
) : ViewModel() {
    private val conversations = mutableMapOf<String, ChatConversation>()

    /** Prénom du compte connecté, pour le message d'accueil ; `null` s'il est inconnu. */
    val ownerFirstName: StateFlow<String?> = authRepository.user
        .map { it?.firstName?.trim()?.takeIf(String::isNotEmpty) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, authRepository.user.value?.firstName?.trim()?.takeIf(String::isNotEmpty))

    fun conversation(petId: String): ChatConversation =
        conversations.getOrPut(petId) {
            ChatConversation(config.petRef(petId), service, viewModelScope, ownerFirstName = { ownerFirstName.value })
        }

    fun cancelAll() {
        conversations.values.forEach { it.cancel() }
    }
}
