/**
 * plainscore — readability scoring and wordy-phrase detection for English prose.
 *
 * The library answers two questions about a passage. $(D plainscore.metrics)
 * answers "how heavy is this", with six published readability formulae
 * computed from one shared tokenisation pass. $(D plainscore.wordy) answers
 * "where is the weight", by locating specific phrases that have a shorter
 * plain-English equivalent.
 *
 * ---
 * import plainscore;
 *
 * const auto r = score("Due to the fact that we utilize numerous tools, we make " ~
 *                      "a decision slowly.");
 * writeln(r.stats.words, " words in ", r.stats.sentences, " sentence");
 * writeln("reading ease ", r.fleschReadingEase);
 *
 * foreach (f; findWordyPhrases(text))
 *     writeln(f.phrase, " -> ", f.replacement);
 * ---
 *
 * $(B What a readability score is and is not.) Every formula here is a function
 * of two surface quantities, sentence length and word length. None of them
 * reads vocabulary, so none can distinguish a clear short sentence from a
 * meaningless one of the same shape, and none knows whether the reader has the
 * background for the subject. They are useful for comparing drafts of the same
 * passage and misleading as an absolute verdict on one passage alone.
 *
 * Syllable counts are estimated, because English orthography does not encode
 * them; the rules are documented in $(D plainscore.syllable) along with tests
 * for cases the heuristic gets wrong.
 *
 * No dependencies beyond Phobos. Everything is `@safe pure`.
 *
 * License: MIT
 */
module plainscore;

public import plainscore.tokenize : Token, words, sentenceCount;
public import plainscore.syllable : syllables;
public import plainscore.metrics : TextStats, Readability, analyse, score,
    fleschReadingEase, fleschKincaidGrade, gunningFog, smogIndex, colemanLiau,
    automatedReadabilityIndex;
public import plainscore.wordy : Category, Finding, findWordyPhrases, wordinessRatio;

@safe unittest
{
    // The package-level import surface is what the documented example uses.
    const string text = "Due to the fact that we utilize numerous tools, we make a decision slowly.";
    const auto r = score(text);
    assert(r.stats.sentences == 1);
    assert(r.stats.words > 0);
    assert(findWordyPhrases(text).length == 4);
    assert(wordinessRatio(text) > 0.0);
    assert(syllables("readability") == 5);
    assert(sentenceCount("One. Two.") == 2);
    assert(words("one two").length == 2);
}
