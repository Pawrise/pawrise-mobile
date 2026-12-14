package com.pawrise.feature.chat

/**
 * Prénom du propriétaire dans les réponses de l'assistant (minimisation des données).
 *
 * Le prénom ne quitte pas le téléphone : l'assistant et son LLM n'écrivent que l'emplacement `{prenom}`
 * (requête `owner_name_placeholder: true`), remplacé ici juste avant l'affichage. Le texte brut, avec
 * l'emplacement, reste celui renvoyé dans l'historique. Sans prénom connu, l'emplacement est retiré avec la
 * virgule et l'espace qui l'entourent (« D'accord {prenom}, … » → « D'accord, … »), mêmes règles que
 * pawrise-assistant (`components/owner_name.py`) et l'app iOS (`OwnerNamePlaceholder.swift`).
 */
object OwnerNamePlaceholder {
    const val TOKEN = "{prenom}"

    /** Variantes qu'un LLM peut produire : casse, accent, espaces dans les accolades. */
    private val variants = Regex("""\{\s*pr[eé]nom\s*\}""", RegexOption.IGNORE_CASE)
    private val announcedByComma = Regex("""\s*,\s*\{prenom\}(?=\s*(?:[,.!?;:…)]|$))""")
    private val sentenceStart = Regex("""(^|[.!?…]\s+)\{prenom\}\s*,?\s*(\S)""")
    private val remaining = Regex("""[ \t]*\{prenom\}""")

    /** Texte à afficher : l'emplacement remplacé par le prénom, ou retiré proprement sans prénom. */
    fun fill(text: String, firstName: String?): String {
        val name = firstName?.trim().orEmpty()
        if (name.isEmpty()) return remove(text)
        return variants.replace(text) { name }
    }

    /** Retire l'emplacement et la ponctuation qui ne servait qu'à lui. */
    fun remove(text: String): String {
        var out = variants.replace(text) { TOKEN }
        if (TOKEN !in out) return out
        out = announcedByComma.replace(out, "")
        // En tête de phrase : « {prenom}, ne vous… » → « Ne vous… ».
        out = sentenceStart.replace(out) { it.groupValues[1] + it.groupValues[2].uppercase() }
        out = remaining.replace(out, "")
        out = Regex("""[ \t]{2,}""").replace(out, " ")
        out = Regex("""[ \t]+([,.])""").replace(out) { it.groupValues[1] }
        out = Regex(""",[ \t]*,""").replace(out, ",")
        return out.trim()
    }

    /**
     * Texte reçu par morceaux (flux de jetons) : un emplacement coupé entre deux morceaux (« {pre » puis
     * « nom} ») n'est jamais affiché tel quel, il attend le morceau suivant.
     */
    class Stream(private val firstName: String?) {
        private val raw = StringBuilder()

        /** Ajoute un morceau et renvoie tout le texte affichable à ce stade. */
        fun append(chunk: String): String {
            raw.append(chunk)
            val open = raw.lastIndexOf("{")
            val safe = if (open >= 0 && raw.indexOf("}", open) < 0) raw.substring(0, open) else raw.toString()
            return fill(safe, firstName)
        }

        /** Fin du flux : le texte complet, morceau en attente compris. */
        fun finish(): String = fill(raw.toString(), firstName)
    }
}
