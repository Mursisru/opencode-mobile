package ai.opencode.feature.voice.jarvis

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class JarvisSpeechTests {
    @Test
    fun phraseBufferEmitsCompleteSentencesAndKeepsTail() {
        val buffer = JarvisSpeech.PhraseBuffer()
        assertEquals(emptyList<String>(), buffer.append("Привет, ").map { it.display })
        assertEquals(emptyList<String>(), buffer.append("мир").map { it.display })
        val first = buffer.append(". Как дела? Ещё")
        assertEquals(listOf("Привет, мир.", "Как дела?"), first.map { it.display })
        assertEquals(listOf("Ещё"), buffer.flush().map { it.display })
        assertEquals(emptyList<String>(), buffer.flush())
    }

    @Test
    fun phraseBufferIgnoresDecimalsAndSplitsLongRuns() {
        val buffer = JarvisSpeech.PhraseBuffer(maxChars = 30, cutAt = 24, minCut = 10)
        assertEquals(emptyList<String>(), buffer.append("Версия 1.5 готова к ").map { it.display })
        val out = buffer.append("работе прямо сейчас без проблем")
        assertTrue(out.isNotEmpty())
        assertTrue(out.all { it.display.length <= 30 })
        val rest = buffer.flush()
        assertTrue(rest.isNotEmpty())
        assertTrue((out + rest).joinToString(" ") { it.raw }.replace(Regex("\\s+"), " ").contains("Версия 1.5 готова к работе прямо сейчас без проблем"))
    }

    @Test
    fun stripMarkdownRemovesCodeLinksAndMarkers() {
        val text = "## Итог\n**Готово**: [ссылка](https://example.com) и `код()`\n- шаг"
        val clean = JarvisSpeech.stripMarkdown(text)
        assertFalse(clean.contains("**"))
        assertFalse(clean.contains("https://"))
        assertFalse(clean.contains("`"))
        assertTrue(clean.contains("ссылка"))
        assertTrue(clean.contains("Итог"))
    }

    @Test
    fun stripMarkdownDropsHashesAndLinks() {
        val text = "Коммит abcdef0123456789abcdef0123456789 готов, ссылка https://example.com/x и www.example.org, короткий 5d13125."
        val clean = JarvisSpeech.stripMarkdown(text)
        assertFalse(clean.contains("abcdef"))
        assertFalse(clean.contains("example"))
        assertFalse(clean.contains("5d13125"))
        assertTrue(clean.contains("Коммит"))
        assertTrue(clean.contains("готов"))
    }

    @Test
    fun speechPartsRoutesRussianToSileroAndLongEnglishToPiper() {
        val parts = JarvisSpeech.speechParts("Привет, Jarvis, как дела? This is a longer English sentence for you.")
        assertTrue(parts.any { it.lang == "ru" && it.engine == "silero" && it.voice == "eugene" })
        assertTrue(parts.any { it.lang == "en" && it.engine == "piper" && it.voice == "ryan" })
        val ru = parts.first { it.lang == "ru" }
        assertTrue(ru.text.contains("джарвис"))
    }

    @Test
    fun speechPartsSpellsUnknownAbbreviationsWithPauses() {
        val latin = JarvisSpeech.speechParts("Проверь XYZ и ФСБ.")
        assertEquals(1, latin.size)
        assertEquals("ru", latin[0].lang)
        assertEquals("Проверь икс, уай, зед и эф, эс, бэ.", latin[0].text)
        val cyr = JarvisSpeech.speechParts("Передай в МВД, ЦРУ и ВВП.")
        assertEquals("Передай в эм, вэ, дэ, цэ, эр, у и вэ, вэ, пэ.", cyr[0].text)
        val caps = JarvisSpeech.speechParts("ЭТО ВСЁ.")
        assertEquals("ЭТО ВСЁ.", caps[0].text)
    }

    @Test
    fun speechPartsKeepsShortEnglishPhrasesInEnglish() {
        val hello = JarvisSpeech.speechParts("Hello!")
        assertEquals(listOf("en"), hello.map { it.lang })
        assertEquals("Hello!", hello[0].text)
        val thanks = JarvisSpeech.speechParts("Thank you.")
        assertEquals(listOf("en"), thanks.map { it.lang })
        assertEquals("Thank you.", thanks[0].text)
        val ok = JarvisSpeech.speechParts("ID проверки — OK.")
        assertEquals(1, ok.size)
        assertEquals("ru", ok[0].lang)
        assertTrue(ok[0].text.contains("окей"))
        val terms = JarvisSpeech.speechParts("Открой GitHub и скажи M4.")
        assertEquals(1, terms.size)
        assertEquals("ru", terms[0].lang)
        assertTrue(terms[0].text.contains("гитхаб"))
        val mixed = JarvisSpeech.speechParts("Привет! Hello! Пока!")
        assertEquals(listOf("ru", "en", "ru"), mixed.map { it.lang })
        val whole = JarvisSpeech.speechParts(
            "ID проверки — OK.\n\nHello! This is Jarvis, checking the English voice. The API returns JSON over HTTPS.",
        )
        assertEquals(listOf("ru", "en"), whole.map { it.lang })
    }

    @Test
    fun speechPartsExpandsNumbers() {
        val parts = JarvisSpeech.speechParts("Осталось 25 минут и 3 задачи.")
        assertEquals(1, parts.size)
        val text = parts[0].text
        assertFalse(text.any { it.isDigit() })
        assertTrue(text.contains("двадцать пять"))
        assertTrue(text.contains("три"))
        assertEquals("две тысячи двадцать шесть", JarvisSpeech.integerToWords(2026))
    }

    @Test
    fun stopPhrasesAreExactAndShort() {
        assertTrue(JarvisSpeech.isStopPhrase("Стоп"))
        assertTrue(JarvisSpeech.isStopPhrase("Джарвис, стоп!"))
        assertTrue(JarvisSpeech.isStopPhrase("хватит"))
        assertTrue(JarvisSpeech.isStopPhrase("Джарвис, остановись пожалуйста"))
        assertTrue(JarvisSpeech.isStopPhrase("замолчи"))
        assertTrue(JarvisSpeech.isStopPhrase("отмена"))
        assertTrue(JarvisSpeech.isStopPhrase("ну всё, хватит"))
        assertTrue(JarvisSpeech.isStopPhrase("Джарвис, Stop."))
        assertTrue(JarvisSpeech.isStopPhrase("Jarvis, stop!"))
        assertTrue(JarvisSpeech.isStopPhrase("Stop it please"))
        assertTrue(JarvisSpeech.isStopPhrase("Please stop talking"))
        assertTrue(JarvisSpeech.isStopPhrase("Be quiet"))
        assertTrue(JarvisSpeech.isStopPhrase("Shut up"))
        assertTrue(JarvisSpeech.isStopPhrase("Quiet"))
        assertFalse(JarvisSpeech.isStopPhrase("Остановись на этом подробнее и объясни"))
        assertFalse(JarvisSpeech.isStopPhrase("Как остановить сервер?"))
        assertFalse(JarvisSpeech.isStopPhrase("Стоп-кран в поезде"))
        assertFalse(JarvisSpeech.isStopPhrase("Stop the music"))
    }

    @Test
    fun hangupPhrasesEndTheCall() {
        assertTrue(JarvisSpeech.isHangupPhrase("Выключи Джарвиса"))
        assertTrue(JarvisSpeech.isHangupPhrase("Выключил Джарвиса."))
        assertTrue(JarvisSpeech.isHangupPhrase("Выключить жарвиса."))
        assertTrue(JarvisSpeech.isHangupPhrase("Джарвис, выключись"))
        assertTrue(JarvisSpeech.isHangupPhrase("Заверши звонок"))
        assertTrue(JarvisSpeech.isHangupPhrase("Положи трубку, пожалуйста"))
        assertTrue(JarvisSpeech.isHangupPhrase("Заверши разговор"))
        assertTrue(JarvisSpeech.isHangupPhrase("Заверши разговор, пожалуйста"))
        assertTrue(JarvisSpeech.isHangupPhrase("Джарвис, заверши чат"))
        assertTrue(JarvisSpeech.isHangupPhrase("Завершись"))
        assertTrue(JarvisSpeech.isHangupPhrase("Завершись, пожалуйста"))
        assertTrue(JarvisSpeech.isHangupPhrase("Закончи разговор"))
        assertTrue(JarvisSpeech.isHangupPhrase("Заверши сессию"))
        assertFalse(JarvisSpeech.isHangupPhrase("Выключи свет в комнате"))
        assertFalse(JarvisSpeech.isHangupPhrase("Заверши задачу"))
        assertFalse(JarvisSpeech.isHangupPhrase("Остановись"))
        assertFalse(JarvisSpeech.isHangupPhrase("Как завершить звонок в приложении?"))
        assertFalse(JarvisSpeech.isHangupPhrase("Как завершить разговор?"))
    }

    @Test
    fun speechPartsUsesSelectedSileroVoice() {
        val parts = JarvisSpeech.speechParts("Привет, Джарвис.", sileroVoice = "aidar")
        assertEquals("aidar", parts.single().voice)
        assertEquals("eugene", JarvisSpeech.speechParts("Привет, Джарвис.").single().voice)
    }

    @Test
    fun matchOptionPicksSpokenLabelOrYesNo() {
        val labels = listOf("Да", "Нет")
        assertEquals("Да", JarvisSpeech.matchOption("да, конечно", labels))
        assertEquals("Нет", JarvisSpeech.matchOption("нет", labels))
        assertNull(JarvisSpeech.matchOption("не знаю", labels))
        val choices = listOf("Открыть браузер", "Запустить тесты", "Ничего")
        assertEquals("Запустить тесты", JarvisSpeech.matchOption("запусти тесты", choices))
        assertEquals("Открыть браузер", JarvisSpeech.matchOption("открыть браузер", choices))
        assertNull(JarvisSpeech.matchOption("потом решим", choices))
    }

    @Test
    fun transliterateHandlesCommonInsertions() {
        val out = JarvisSpeech.transliterateLatinRu("Открой OpenCode и проверь GitHub")
        assertTrue(out.contains("опенкод"))
        assertTrue(out.contains("гитхаб"))
        assertNotNull(JarvisSpeech.transliterateLatinRu("xyz"))
    }
}
