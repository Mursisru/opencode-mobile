package ai.opencode.feature.voice.jarvis

/** One spoken segment: Russian goes to Silero, English to Piper. */
data class JarvisSpeechSegment(val lang: String, val engine: String, val voice: String, val text: String)

/** A display phrase for the call screen and the raw source it was cut from. */
data class JarvisPhrase(val display: String, val raw: String)

/**
 * Pure text helpers for the Jarvis voice call: streamed assistant Markdown is cut into phrases
 * for captions and split into Russian/English TTS segments. Mirrors the desktop GUI's speech
 * text so the phone call sounds and reads the same.
 */
object JarvisSpeech {
    private const val ENGLISH_MIN_WORDS = 3
    private const val DEFAULT_MAX_CHARS = 180
    private const val DEFAULT_CUT_AT = 160
    private const val DEFAULT_MIN_CUT = 40

    /**
     * Cuts streamed assistant text into sentences/phrases. Complete sentence endings (`.`, `!`,
     * `?`, `…` followed by whitespace or the end) are emitted as soon as they arrive; an
     * over-long run is cut at a space; [flush] emits the unfinished tail when a text part ends.
     */
    class PhraseBuffer(
        private val maxChars: Int = DEFAULT_MAX_CHARS,
        private val cutAt: Int = DEFAULT_CUT_AT,
        private val minCut: Int = DEFAULT_MIN_CUT,
    ) {
        private val pending = StringBuilder()
        private val sentenceEnd = Regex("""[.!?…]+(?=\s|$)""")

        fun append(delta: String): List<JarvisPhrase> {
            if (delta.isEmpty()) return emptyList()
            pending.append(delta)
            return drain(force = false)
        }

        fun flush(): List<JarvisPhrase> = drain(force = true)

        fun clear() {
            pending.clear()
        }

        private fun drain(force: Boolean): List<JarvisPhrase> {
            val out = ArrayList<JarvisPhrase>()
            while (true) {
                val buf = pending.toString()
                if (buf.isBlank()) break
                var piece: String? = null
                val match = sentenceEnd.find(buf)
                if (match != null) {
                    piece = buf.substring(0, match.range.last + 1)
                } else if (buf.length > maxChars) {
                    val cut = buf.lastIndexOf(' ', cutAt.coerceAtMost(buf.length - 1))
                    if (cut > minCut) piece = buf.substring(0, cut)
                }
                if (piece == null && force) piece = buf
                if (piece == null) break
                pending.delete(0, piece.length)
                val display = stripMarkdown(piece)
                if (display.isNotEmpty()) out += JarvisPhrase(display = display, raw = piece.trim())
            }
            if (force) pending.clear()
            return out
        }
    }

    private val codeFence = Regex("```[\\s\\S]*?```")
    private val inlineCode = Regex("`([^`]*)`")
    private val image = Regex("!\\[[^\\]]*\\]\\([^)]*\\)")
    private val link = Regex("\\[([^\\]]+)\\]\\([^)]*\\)")
    private val heading = Regex("(?m)^\\s{0,3}#{1,6}\\s+")
    private val bullet = Regex("(?m)^\\s*[-*+]\\s+")
    private val emphasis = Regex("[*_~]{1,3}")
    private val url = Regex("(?i)(?:https?://|ftp://|www\\.)\\S+")
    private val bareDomain = Regex("(?i)\\b(?:[a-z0-9-]+\\.)+(?:com|ru|org|net|io|dev|ai|app|gov|edu|co|me|info|xyz)(?:/\\S*)?\\b")
    private val email = Regex("\\b[\\w.+-]+@[\\w-]+\\.[\\w.-]+\\b")
    private val uuid = Regex("\\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\\b")
    private val hexToken = Regex("\\b(?=[0-9a-fA-F]{7,}\\b)(?=[0-9a-fA-F]*[a-fA-F])[0-9a-fA-F]+\\b")
    private val mixedId = Regex("\\b(?=[A-Za-z0-9_-]{12,}\\b)(?=[A-Za-z0-9_-]*\\d)(?=[A-Za-z0-9_-]*[A-Za-z])[A-Za-z0-9_-]+\\b")
    private val longToken = Regex("[A-Za-z0-9+/]{32,}={0,2}")
    private val longDigits = Regex("\\b\\d{16,}\\b")
    private val spaces = Regex("\\s+")

    /** Readable plain text for captions and speech (markdown, code and URLs are not voiced). */
    fun stripMarkdown(text: String): String {
        var t = text
        t = codeFence.replace(t, " ")
        t = inlineCode.replace(t, "$1")
        t = image.replace(t, " ")
        t = link.replace(t, "$1")
        t = url.replace(t, " ")
        t = bareDomain.replace(t, " ")
        t = email.replace(t, " ")
        // Voice-mode safety net: never read long hashes/IDs even if the model ignored the prompt.
        t = uuid.replace(t, " ")
        t = hexToken.replace(t, " ")
        t = mixedId.replace(t, " ")
        t = longToken.replace(t, " ")
        t = longDigits.replace(t, " ")
        t = heading.replace(t, "")
        t = bullet.replace(t, "")
        t = emphasis.replace(t, "")
        t = t.replace('|', ' ')
        return t.replace(spaces, " ").trim()
    }

    private val scriptRuns = Regex("""[A-Za-z]+(?:['’-][A-Za-z]+)*|[А-Яа-яЁё]+""")
    private val latinWords = Regex("[A-Za-z]+")
    private val whitespace = Regex("\\s+")
    private val cyrillic = Regex("[\u0400-\u04FF]")
    private val allCapsToken = Regex("^[A-Z]{2,}$")
    private val possessive = Regex("['’]s$")

    // Unambiguous English sentence words: a short Latin run containing one is an English phrase
    // even with 1–2 words (greetings, articles, pronouns, auxiliaries), unlike inline terms such
    // as API, GitHub, M4 or OK.
    private val englishHints = setOf(
        "the", "this", "that", "these", "those", "is", "are", "was", "were", "am", "be", "been",
        "being", "i", "you", "he", "she", "we", "they", "me", "him", "her", "us", "them", "my",
        "your", "his", "our", "their", "do", "does", "did", "have", "has", "had", "can", "could",
        "should", "would", "will", "shall", "may", "might", "must", "what", "who", "whom", "whose",
        "which", "where", "when", "why", "how", "hello", "hi", "hey", "goodbye", "bye", "thanks",
        "thank", "please", "sorry", "welcome", "good", "great", "morning", "evening", "afternoon",
        "night",
    )

    private fun baseLatinWord(token: String): String =
        possessive.replace(token.lowercase(), "").replace("'", "").replace("’", "")

    /**
     * Whether a short Latin run (1–2 words) is an English phrase rather than a Russian inline
     * term. [latinOnly] is true when the whole text has no Cyrillic at all (standalone English).
     */
    private fun looksEnglishPhrase(text: String, latinOnly: Boolean): Boolean {
        val tokens = latinWords.findAll(text).map { it.value }.toList()
        if (tokens.isEmpty()) return false
        for (token in tokens) {
            if (allCapsToken.matches(token)) continue // all-caps abbreviation (API, OK…)
            if (baseLatinWord(token) in englishHints) return true
        }
        // Standalone abbreviations or single-letter+digit tokens (M4) stay Russian.
        if (tokens.all { allCapsToken.matches(it) || it.length == 1 }) return false
        if (!latinOnly) return false
        if (tokens.size >= 2) return tokens.any { baseLatinWord(it) !in LATIN_WORDS }
        return baseLatinWord(tokens[0]) !in LATIN_WORDS
    }

    /**
     * Splits readable text into speech segments: Cyrillic runs go to Silero with numbers and
     * short Latin insertions spoken in Russian; long Latin runs (3+ words) go to Piper English.
     */
    fun speechParts(text: String, sileroVoice: String = "eugene"): List<JarvisSpeechSegment> {
        val t = stripMarkdown(text)
        if (t.isEmpty()) return emptyList()
        data class Run(var lang: String, var text: String)
        val raw = ArrayList<Run>()
        var last = 0
        for (match in scriptRuns.findAll(t)) {
            val between = t.substring(last, match.range.first)
            val first = match.value[0]
            val lang = if (first in 'A'..'Z' || first in 'a'..'z') "en" else "ru"
            if (raw.isNotEmpty()) {
                raw[raw.size - 1].text += between
            } else if (between.isNotBlank()) {
                raw += Run(lang, between)
            }
            raw += Run(lang, match.value)
            last = match.range.last + 1
        }
        if (last < t.length) {
            val tail = t.substring(last)
            if (raw.isNotEmpty()) raw[raw.size - 1].text += tail else if (tail.isNotBlank()) raw += Run("ru", tail)
        }
        val merged = ArrayList<Run>()
        for (run in raw) {
            val prev = merged.lastOrNull()
            if (prev != null && prev.lang == run.lang) prev.text += run.text else merged += Run(run.lang, run.text)
        }
        val converted = ArrayList<Run>()
        val latinOnly = !cyrillic.containsMatchIn(t)
        for (run in merged) {
            var lang = run.lang
            var runText = run.text
            if (lang == "en" && latinWords.findAll(runText).count() < ENGLISH_MIN_WORDS && !looksEnglishPhrase(runText, latinOnly)) {
                lang = "ru"
                runText = transliterateLatinRu(runText)
            }
            val prev = converted.lastOrNull()
            if (prev != null && prev.lang == lang) prev.text += runText else converted += Run(lang, runText)
        }
        val out = ArrayList<JarvisSpeechSegment>()
        for (group in converted) {
            val clean = whitespace.replace(group.text, " ").trim()
            if (clean.isEmpty()) continue
            if (group.lang == "ru") {
                out += JarvisSpeechSegment("ru", "silero", sileroVoice, normalizeNumbersRu(spellCyrillicAbbreviations(clean)))
            } else {
                out += JarvisSpeechSegment("en", "piper", "ryan", clean)
            }
        }
        return out
    }

    // --- Russian numbers (Silero skips digits) ---

    private val ONES_M = arrayOf(
        "ноль", "один", "два", "три", "четыре", "пять", "шесть", "семь", "восемь", "девять",
        "десять", "одиннадцать", "двенадцать", "тринадцать", "четырнадцать", "пятнадцать",
        "шестнадцать", "семнадцать", "восемнадцать", "девятнадцать",
    )
    private val ONES_F = arrayOf(
        "ноль", "одна", "две", "три", "четыре", "пять", "шесть", "семь", "восемь", "девять",
        "десять", "одиннадцать", "двенадцать", "тринадцать", "четырнадцать", "пятнадцать",
        "шестнадцать", "семнадцать", "восемнадцать", "девятнадцать",
    )
    private val TENS = arrayOf("", "", "двадцать", "тридцать", "сорок", "пятьдесят", "шестьдесят", "семьдесят", "восемьдесят", "девяносто")
    private val HUNDREDS = arrayOf("", "сто", "двести", "триста", "четыреста", "пятьсот", "шестьсот", "семьсот", "восемьсот", "девятьсот")
    private val THOUSAND_FORMS = arrayOf("тысяча", "тысячи", "тысяч")
    private val MILLION_FORMS = arrayOf("миллион", "миллиона", "миллионов")
    private val BILLION_FORMS = arrayOf("миллиард", "миллиарда", "миллиардов")
    private val numberToken = Regex("\\d+")

    private fun plural(n: Long, forms: Array<String>): String {
        val a = n % 100
        val b = n % 10
        return when {
            a in 11..19 -> forms[2]
            b in 2..4 -> forms[1]
            b == 1L -> forms[0]
            else -> forms[2]
        }
    }

    private fun triad(n: Int, feminine: Boolean): String {
        val out = ArrayList<String>()
        val h = n / 100
        val rest = n % 100
        if (h > 0) out += HUNDREDS[h]
        if (rest >= 20) {
            out += TENS[rest / 10]
            val o = rest % 10
            if (o > 0) out += (if (feminine) ONES_F else ONES_M)[o]
        } else if (rest > 0) {
            out += (if (feminine) ONES_F else ONES_M)[rest]
        }
        return out.joinToString(" ")
    }

    fun integerToWords(value: Long): String {
        val n = kotlin.math.abs(value)
        if (n == 0L) return "ноль"
        if (n > 999_999_999_999L) return n.toString()
        val parts = ArrayList<String>()
        val billions = (n / 1_000_000_000L).toInt()
        val millions = ((n % 1_000_000_000L) / 1_000_000L).toInt()
        val thousands = ((n % 1_000_000L) / 1000L).toInt()
        val rest = (n % 1000L).toInt()
        if (billions > 0) {
            parts += triad(billions, false)
            parts += plural(billions.toLong(), BILLION_FORMS)
        }
        if (millions > 0) {
            parts += triad(millions, false)
            parts += plural(millions.toLong(), MILLION_FORMS)
        }
        if (thousands > 0) {
            parts += triad(thousands, true)
            parts += plural(thousands.toLong(), THOUSAND_FORMS)
        }
        if (rest > 0) parts += triad(rest, false)
        val text = parts.joinToString(" ")
        return if (value < 0) "минус $text" else text
    }

    /** Expands integer runs (and simple decimals) into Russian words. */
    fun normalizeNumbersRu(text: String): String {
        var t = Regex("\\d+[.,]\\d+").replace(text) { match ->
            val token = match.value
            val sep = token.indexOfFirst { it == '.' || it == ',' }
            val whole = token.substring(0, sep).toLongOrNull() ?: return@replace token
            val frac = token.substring(sep + 1)
            val digits = frac.map { d -> ONES_M[d.digitToInt()] }.joinToString(" ")
            "${integerToWords(whole)} точка $digits"
        }
        t = numberToken.replace(t) { match -> match.value.toLongOrNull()?.let(::integerToWords) ?: match.value }
        return t
    }

    // --- Short Latin insertions spoken by the Russian voice ---

    private val LATIN_WORDS: Map<String, String> = mapOf(
        "jarvis" to "джарвис", "opencode" to "опенкод", "openrouter" to "опенроутер", "openai" to "опенэйай",
        "github" to "гитхаб", "gitlab" to "гитлаб", "readme" to "ридми", "npm" to "энпиэм", "npx" to "энпиэкс",
        "api" to "эйпиай", "ai" to "эйай", "llm" to "элэлэм", "llms" to "элэлэмс", "mcp" to "эмсипи",
        "stt" to "эстити", "tts" to "титиэс", "gui" to "гуи", "ui" to "юай", "ux" to "юикс", "url" to "урл",
        "urls" to "урлы", "json" to "джейсон", "jsonc" to "джейсонси", "html" to "эйчтиэмэл", "css" to "сиэсэс",
        "http" to "эйчититипи", "https" to "эйчититипиэс", "cpu" to "сипию", "ram" to "рам", "gpu" to "джипию",
        "os" to "ос", "id" to "айди", "ok" to "окей", "okay" to "окей", "ptt" to "питити", "vad" to "вад",
        "asr" to "эйэсар", "tls" to "тиэлэс", "ffmpeg" to "эфэфэмпег", "whisper" to "виспер", "vosk" to "воск",
        "silero" to "силеро", "edge" to "эдж", "windows" to "виндовс", "powershell" to "пауэршелл",
        "python" to "пайтон", "node" to "ноуд", "js" to "джейэс", "ts" to "тиэс", "deepseek" to "дипсик",
        "flash" to "флеш", "realtime" to "риалтайм", "live" to "лайв", "wake" to "вейк", "word" to "ворд",
        "gpt" to "джипити", "chat" to "чат", "voice" to "войс", "agent" to "агент", "plugin" to "плагин",
        "plugins" to "плагины", "skill" to "скилл", "skills" to "скиллы", "model" to "модель", "models" to "модели",
        "build" to "билд", "plan" to "план", "file" to "файл", "files" to "файлы", "test" to "тест",
        "tests" to "тесты", "error" to "эррор", "browser" to "браузер", "server" to "сервер", "client" to "клиент",
        "prompt" to "промпт", "context" to "контекст", "session" to "сессия", "token" to "токен", "tokens" to "токены",
        "code" to "код", "tool" to "тул", "tools" to "тулс", "hook" to "хук", "hooks" to "хуки", "stop" to "стоп",
        "start" to "старт", "yes" to "есс", "no" to "ноу", "hello" to "хеллоу", "hi" to "хай", "max" to "макс",
        "high" to "хай", "low" to "лоу", "medium" to "медиум", "minimal" to "минимал", "text" to "текст",
        "app" to "эпп", "auto" to "авто", "free" to "фри", "pro" to "про", "audio" to "аудио", "video" to "видео",
        "design" to "дизайн", "dark" to "дарк", "light" to "лайт", "power" to "пауэр", "discord" to "дискорд",
        "telegram" to "телеграм", "youtube" to "ютуб", "google" to "гугл", "microsoft" to "майкрософт",
        "steam" to "стим", "blender" to "блендер", "android" to "андроид", "linux" to "линукс", "macos" to "макос",
        "chrome" to "хром", "firefox" to "фаерфокс", "review" to "ревью", "release" to "релиз", "commit" to "коммит",
        "branch" to "брэнч", "merge" to "мердж", "diff" to "дифф", "repo" to "репо", "docs" to "докс",
        "markdown" to "маркдаун", "english" to "инглиш", "russian" to "рашн", "script" to "скрипт",
        "scripts" to "скрипты", "setup" to "сетап", "config" to "конфиг", "log" to "лог", "logs" to "логи",
        "bug" to "баг", "fix" to "фикс", "feature" to "фича", "features" to "фичи", "version" to "версия",
        "the" to "зэ", "this" to "зис", "that" to "зэт", "then" to "зэн", "with" to "виз", "for" to "фор",
        "and" to "энд", "or" to "ор", "of" to "оф", "to" to "ту", "in" to "ин", "is" to "из", "it" to "ит",
        "on" to "он", "my" to "май", "you" to "ю", "we" to "ви", "be" to "би", "are" to "а", "was" to "воз",
        "not" to "нот", "goodbye" to "гудбай", "weather" to "везер", "music" to "мьюзик", "computer" to "компьютер",
        "window" to "виндоу", "future" to "фьючер", "question" to "квесчен", "answer" to "ансер",
        "language" to "ленгвидж", "thinking" to "синкинг", "today" to "тудэй", "tomorrow" to "тумороу",
        "welcome" to "велком", "please" to "плиз", "sorry" to "сорри", "thanks" to "сэнкс", "thank" to "сэнк",
        "simple" to "симпл", "little" to "литтл", "people" to "пипл", "world" to "ворлд", "interface" to "интерфейс",
        "keyboard" to "клавиатура", "mouse" to "маус", "openapi" to "опенэйпиай", "graphql" to "графкьюэл",
        "sql" to "эс кью эл", "mysql" to "май эс кью эл", "postgres" to "постгрес", "postgresql" to "постгрес кью эл",
        "redis" to "рэдис", "docker" to "докер", "typescript" to "тайпскрипт", "javascript" to "джаваскрипт",
        "react" to "реакт", "svelte" to "свелт", "electron" to "электрон", "vite" to "вит", "webpack" to "вебпак",
        "shell" to "шелл", "cli" to "сиэлай", "sdk" to "эсдикей", "vscode" to "вээс код", "git" to "гит",
        "pr" to "пиар", "png" to "пиэнджи", "jpg" to "джейпег", "pdf" to "пидиэф", "mp3" to "эмпитри",
        "mp4" to "эмпифо", "wav" to "вейв", "xml" to "иксэмэл", "yaml" to "ямл", "toml" to "томл",
        "jsx" to "джейэсэкс", "tsx" to "тиэсэкс", "jwt" to "джей ви ти", "websocket" to "вебсокет",
        "backend" to "бэкенд", "frontend" to "фронтенд", "devops" to "девопс", "pipeline" to "пайплайн",
        "pipelines" to "пайплайны",
    )
    private val LATIN_LETTERS: Map<Char, String> = mapOf(
        'a' to "эй", 'b' to "би", 'c' to "си", 'd' to "ди", 'e' to "и", 'f' to "эф", 'g' to "джи",
        'h' to "эйч", 'i' to "ай", 'j' to "джей", 'k' to "кей", 'l' to "эл", 'm' to "эм", 'n' to "эн",
        'o' to "оу", 'p' to "пи", 'q' to "кью", 'r' to "ар", 's' to "эс", 't' to "ти", 'u' to "ю",
        'v' to "ви", 'w' to "дабл ю", 'x' to "икс", 'y' to "уай", 'z' to "зед",
    )
    private val LATIN_BASE: Map<Char, String> = mapOf(
        'a' to "а", 'b' to "б", 'c' to "к", 'd' to "д", 'e' to "е", 'f' to "ф", 'g' to "г",
        'h' to "х", 'i' to "и", 'j' to "дж", 'k' to "к", 'l' to "л", 'm' to "м", 'n' to "н",
        'o' to "о", 'p' to "п", 'q' to "к", 'r' to "р", 's' to "с", 't' to "т", 'u' to "у",
        'v' to "в", 'w' to "в", 'x' to "кс", 'y' to "и", 'z' to "з",
    )

    // Silero glues spaced letters into one fast burst; a comma gives a short, clear pause
    // without the long sentence pauses a period adds.
    private const val LETTER_PAUSE = ", "
    private val CYRILLIC_LETTERS: Map<Char, String> = mapOf(
        'а' to "а", 'б' to "бэ", 'в' to "вэ", 'г' to "гэ", 'д' to "дэ", 'е' to "е", 'ё' to "ё",
        'ж' to "жэ", 'з' to "зэ", 'и' to "и", 'й' to "и краткое", 'к' to "ка", 'л' to "эл",
        'м' to "эм", 'н' to "эн", 'о' to "о", 'п' to "пэ", 'р' to "эр", 'с' to "эс", 'т' to "тэ",
        'у' to "у", 'ф' to "эф", 'х' to "ха", 'ц' to "цэ", 'ч' to "че", 'ш' to "ша", 'щ' to "ща",
        'ъ' to "твёрдый знак", 'ы' to "ы", 'ь' to "мягкий знак", 'э' to "э", 'ю' to "ю", 'я' to "я",
    )
    private val CYRILLIC_ABBREV_SKIP = setOf(
        "ДА", "НЕТ", "ЧТО", "ЭТО", "ЭТА", "ЭТИ", "ЭТОТ", "ТАК", "КАК", "ТАМ", "ТУТ", "ВОТ",
        "УЖЕ", "ЕЩЁ", "ВСЕ", "ВСЁ", "МЫ", "ВЫ", "ТЫ", "ОН", "ОНА", "ОНИ", "ИЛИ", "НО",
        "ПРИВЕТ", "ПОКА", "МИР", "ВУЗ", "ЗАГС", "МИД", "МХАТ", "ТАСС", "РАН", "СПА", "РОСТ",
        "КОД", "ЧАТ", "ФАЙЛ", "ТЕКСТ",
    )
    private val cyrillicAbbrev = Regex("(?<![\\p{L}\\p{N}_-])[А-ЯЁ]{2,5}(?![\\p{L}\\p{N}_-])")

    private fun spellCyrillicAbbreviations(text: String): String =
        cyrillicAbbrev.replace(text) { match ->
            val token = match.value
            if (token in CYRILLIC_ABBREV_SKIP) token
            else token.map { CYRILLIC_LETTERS[it.lowercaseChar()] ?: it.toString() }.joinToString(LETTER_PAUSE)
        }

    private val latinToken = Regex("""[A-Za-z]+(?:['’][A-Za-z]+)*(?:-[A-Za-z]+(?:['’][A-Za-z]+)*)*""")

    private fun latinWordToRu(raw: String): String {
        val rawToken = raw.replace("’", "'")
        var word = rawToken.replace(Regex("['']s$", RegexOption.IGNORE_CASE), "").replace("'", "").lowercase()
        if (word.isEmpty()) return ""
        LATIN_WORDS[word]?.let { return it }
        if (word.length == 1) return LATIN_LETTERS[word[0]] ?: word
        if (rawToken.length == word.length && rawToken.all { it.isUpperCase() } && word.length in 2..5) {
            return word.map { LATIN_LETTERS[it] ?: it.toString() }.joinToString(LETTER_PAUSE)
        }
        if (word.length > 2 && word.endsWith('e') && word[word.length - 2] !in "aeiouy") {
            word = word.dropLast(1)
        }
        val out = StringBuilder()
        var i = 0
        while (i < word.length) {
            val rest = word.substring(i)
            val two = rest.take(2)
            val three = rest.take(3)
            val four = rest.take(4)
            when {
                four == "tion" -> { out.append("шен"); i += 4 }
                four == "sion" -> { out.append("жн"); i += 4 }
                four == "ture" -> { out.append("чер"); i += 4 }
                four == "eigh" -> { out.append("эй"); i += 4 }
                three == "igh" -> { out.append("ай"); i += 3 }
                three == "tch" || three == "sch" -> { out.append("ч"); i += 3 }
                three == "dge" -> { out.append("дж"); i += 3 }
                two == "gh" -> { i += 2 }
                two == "ph" -> { out.append("ф"); i += 2 }
                two == "sh" -> { out.append("ш"); i += 2 }
                two == "ch" -> { out.append("ч"); i += 2 }
                two == "th" -> { out.append("з"); i += 2 }
                two == "ck" -> { out.append("к"); i += 2 }
                two == "qu" -> { out.append("кв"); i += 2 }
                two == "wh" -> { out.append("в"); i += 2 }
                two == "ng" -> { out.append("нг"); i += 2 }
                two == "oo" -> { out.append("у"); i += 2 }
                two == "ee" || two == "ea" -> { out.append("и"); i += 2 }
                two == "ai" || two == "ay" || two == "ey" -> { out.append("эй"); i += 2 }
                two == "oi" || two == "oy" -> { out.append("ой"); i += 2 }
                two == "ou" || two == "ow" -> { out.append("ау"); i += 2 }
                two == "au" || two == "aw" -> { out.append("о"); i += 2 }
                two == "ew" -> { out.append("ью"); i += 2 }
                two == "kn" && i == 0 -> { out.append("н"); i += 2 }
                two == "wr" && i == 0 -> { out.append("р"); i += 2 }
                else -> {
                    val ch = word[i]
                    val next = word.getOrNull(i + 1) ?: ' '
                    when (ch) {
                        'c' -> out.append(if (next in "eiy") "с" else "к")
                        'g' -> out.append(if (next in "eiy") "дж" else "г")
                        'y' -> out.append(if (i == 0) "й" else "и")
                        'e' -> out.append(if (i == 0) "э" else "е")
                        else -> out.append(LATIN_BASE[ch] ?: ch.toString())
                    }
                    i++
                }
            }
        }
        return out.toString()
    }

    /** Practical Russian transcription of Latin words (the desktop GUI's transliteration idea). */
    fun transliterateLatinRu(text: String): String {
        var t = latinToken.replace(text) { match -> match.value.split('-').joinToString(" ") { latinWordToRu(it) } }
        t = Regex("([\\u0400-\\u04FF])(\\d)").replace(t, "$1 $2")
        t = Regex("(\\d)([\\u0400-\\u04FF])").replace(t, "$1 $2")
        return t
    }

    // --- Voice commands and question answers ---

    private val nonLetters = Regex("[^\\p{L}\\s]")
    private val stopCore = setOf(
        "стоп", "хватит", "остановись", "останови", "остановить", "замолчи", "замолкни", "помолчи",
        "молчи", "тихо", "тише", "прекрати", "перестань", "отмена", "отмени", "отменить",
        "прерви", "прервись", "отбой",
        "stop", "halt", "cancel", "enough", "quiet", "silence", "freeze",
    )
    private val stopPhrases = setOf("shut up", "be quiet", "stop talking", "stop speaking")
    private val stopIgnored = setOf("джарвис", "джарвиса", "джарвису", "пожалуйста", "jarvis")
    private val stopFillers = setOf(
        "ну", "а", "же", "уже", "прямо", "сейчас", "это", "все", "давай",
        "please", "now", "it", "that", "just", "be", "talking", "speaking",
    )
    private val hangupPhrases = setOf(
        "выключись", "отключись",
        "выключи джарвиса", "отключи джарвиса", "выключи голосового помощника", "отключи голосового помощника",
        "заверши звонок", "закончи звонок", "положи трубку", "заверши сеанс", "закончи сеанс",
        "заверши разговор", "закончи разговор", "заверши чат", "закончи чат",
        "заверши беседу", "заверши диалог", "заверши сессию", "завершись", "завершайся",
        "закончись", "заверши", "закончи",
        "конец связи", "пока джарвис", "до свидания джарвис",
        "hang up", "end call", "end the call", "end conversation", "end the conversation",
        "end chat", "end the chat", "disconnect", "goodbye jarvis", "bye jarvis",
    )
    private val hangupSelfOnly = setOf(
        "завершись", "завершайся", "закончись", "выключись", "отключись", "заверши", "закончи",
    )
    private val hangupFillers = setOf("джарвис", "jarvis", "пожалуйста", "ну", "всё", "все", "давай", "сейчас")

    private fun normalizedWords(text: String): List<String> {
        val lowered = text.lowercase().replace('ё', 'е')
        val normalized = whitespace.replace(nonLetters.replace(lowered, " "), " ").trim()
        return if (normalized.isEmpty()) emptyList() else normalized.split(' ')
    }

    /** Whether the utterance is a short stop/interrupt command rather than a new request. */
    fun isStopPhrase(text: String): Boolean {
        val words = normalizedWords(text).filter { it !in stopIgnored }
        if (words.isEmpty() || words.size > 3) return false
        if (words.joinToString(" ") in stopPhrases) return true
        val core = words.filter { it !in stopFillers }
        if (core.isEmpty() || core.size > 2) return false
        return core.all { it in stopCore } && core.any { it in stopCore }
    }

    /** Whether the utterance asks to end the call ("заверши разговор", "выключи Джарвиса", ...). */
    fun isHangupPhrase(text: String): Boolean {
        val words = normalizedWords(text)
        if (words.isEmpty()) return false
        if (words.joinToString(" ") in hangupPhrases) return true
        if (words.size > 6) return false
        // Questions ("как завершить звонок?") are not commands.
        if (words.first() in setOf("как", "что", "где", "почему", "зачем", "когда", "можно", "скажи")) return false
        val set = words.toSet()
        val hasJarvis = set.any { word ->
            word == "jarvis" || listOf("джарвис", "жарвис", "дарвис", "джарвиз", "жарвиз").any { word.startsWith(it) }
        }
        val hasOff = set.any {
            it.startsWith("выключ") || it.startsWith("отключ") || it.startsWith("заверш") ||
                it.startsWith("законч") || it.startsWith("заканчив") || it.startsWith("полож")
        }
        val hasObject = set.any {
            it.startsWith("звон") || it.startsWith("сеанс") || it.startsWith("связ") ||
                it.startsWith("трубк") || it.startsWith("помощник") || it.startsWith("голос") ||
                it.startsWith("разговор") || it.startsWith("чат") || it.startsWith("бесед") ||
                it.startsWith("диалог") || it.startsWith("сесси")
        }
        if (hasOff && hasJarvis) return true
        if (hasOff && hasObject) return true
        val core = words.filter { it !in hangupFillers }
        return core.isNotEmpty() && core.all { it in hangupSelfOnly }
    }

    private val YES_WORDS = setOf("да", "ага", "конечно", "верно", "точно", "подтверждаю", "подходит", "ок", "окей", "yes", "yeah", "sure", "ok", "okay")
    private val NO_WORDS = setOf("нет", "неа", "не", "не надо", "не нужно", "отмена", "отмени", "отменить", "no", "nope", "cancel")

    private fun normalizeAnswer(text: String): String =
        whitespace.replace(nonLetters.replace(text.lowercase(), " "), " ").trim()

    /** Matches a spoken answer to one of the offered option labels, or null for a free answer. */
    fun matchOption(spoken: String, labels: List<String>): String? {
        if (labels.isEmpty()) return null
        val said = normalizeAnswer(spoken)
        if (said.isEmpty()) return null
        val normalizedLabels = labels.map { it to normalizeAnswer(it) }
        normalizedLabels.firstOrNull { (_, label) -> label.isNotEmpty() && (said == label || said.contains(label)) }?.let { return it.first }
        normalizedLabels.firstOrNull { (_, label) -> label.isNotEmpty() && label.contains(said) && said.length >= 3 }?.let { return it.first }
        if (said in YES_WORDS) {
            normalizedLabels.firstOrNull { (_, label) -> label.startsWith("да") || label in setOf("yes", "ok", "okay", "подтвердить", "подтверждаю") }?.let { return it.first }
        }
        if (said in NO_WORDS) {
            normalizedLabels.firstOrNull { (_, label) -> label.startsWith("нет") || label in setOf("no", "cancel", "отмена", "отменить") }?.let { return it.first }
        }
        // Single distinctive word overlap: "включи браузер" picks an option "Браузер".
        val saidTokens = said.split(' ').filter { it.length >= 3 }.toSet()
        if (saidTokens.isNotEmpty()) {
            var best: Pair<String, Int>? = null
            for ((original, label) in normalizedLabels) {
                val overlap = label.split(' ').count { it.isNotEmpty() && it in saidTokens }
                if (overlap > (best?.second ?: 0)) best = original to overlap
            }
            if (best != null && best.second >= 1) return best.first
        }
        return null
    }
}
