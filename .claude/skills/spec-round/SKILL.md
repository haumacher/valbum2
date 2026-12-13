---
name: spec-round
description: Discuss a VAlbum2 feature or complaint with the user until it is agreed, ground it in the code, and file a GitHub issue whose plan can be executed with no further question — without implementing anything. Use when the user wants to discuss, specify or plan features ("we discuss new features", "do no implementation", "file an issue for…"), or reports something that should become a ticket rather than a fix now.
---

# Spec round

The product of a spec round is an issue at `haumacher/valbum2` that an agent can execute per
`valbum-workflow` without asking anyone anything. Nothing in the repository's code changes during
the round. A round may yield several issues; each is discussed to the end before it is filed.

## 1. Ground before answering

The user describes what they see, often by quoting a text from the screen. Before the first reply,
find it in the code:

- A quoted text: grep the German in `valbum_ui/lib/l10n/app_de.arb`, take the key, find its callers.
- A value ("the default should be 0.71"): find the constant, everything that reads it, the tests
  that assert it, and whether stored data (`space.json`, settings) carries its own copy.
- A misbehaviour ("the mouse loses the slider"): find the cause, not the symptom — which widget is
  rebuilt, which key changes, which timer fires. Then check why the existing test did not catch it.

Reply with what the code does today, with `file:line`, in two or three sentences. Where the user's
description and the code differ, say so plainly; the user corrects in one line if the reading was
theirs ("only 'More like this' uses this value").

## 2. Propose, do not survey

- Put one concrete proposal on the table: the new value, the new text in full, the new behaviour.
  Alternatives only when they differ in something the user would care about, and then with a
  recommendation.
- Texts are proposed in the language the user quoted, complete and final, following
  "Talking to the user" in `CLAUDE.md`. A text the user calls nonsense is usually better removed
  than rephrased; check whether it is needed at all, and whether the thing it explains should be
  shown at all.
- Ask only what changes the plan and cannot be read from the code. Number the questions so the
  user can answer "4 and 5 I'd keep". Answer the user's own questions from the code first
  ("what is the context of 10?" — say where it appears and when).
- A correction on one item is a rule for all like it. State the rule back once and apply it to
  everything still open, without asking again per item.
- A decision stated plainly that the user does not contest stands. It goes into the issue, and
  into the final report as one made alone.

## 3. Keep the open list

Hold a list of what is agreed and what is open, and do not file while anything is open. Before
filing, walk the plan as the executing agent would: every value, every text, every file, what
happens to existing data, what is left alone. Each gap is a question to ask now or a decision to
take and report.

When the discussion spawns a second topic ("maybe a scan over all texts would help"), it becomes
its own issue. Do not file it until its own discussion is done; the user may want it worked
through here first. Where two issues touch the same code, write into both which one owns what.

## 4. A bulk pass

For a sweep over many items (all texts, all settings, all dialogs):

1. Read everything, collect the candidates, and show a first batch of about ten: number, where it
   appears, before, after.
2. Take the corrections, derive the rules, show the next batch already following them.
3. After a few batches the rules are stable. When the user hands over ("go ahead on your own"),
   finish the rest under those rules without further questions.
4. Check the finished list mechanically before filing — for texts: every key exists, no key twice,
   placeholders equal in both languages, braces balanced, no English sentence starts with a
   placeholder, and which placeholders change so their callers are named in the plan.
5. Rules that will hold beyond this issue go into `CLAUDE.md` in a few lines, committed and pushed
   on their own. That is the one change a spec round makes to the repository.

## 5. The issue

Write it for a reader who has not seen the conversation.

- **Title**: the outcome, with the deciding values in it.
- **Why**: what the user sees today and what is wrong with it, in their terms.
- **Today**: the code as it is — files, symbols, constants, the cause of a bug.
- **Decided**: every agreed value, text and behaviour, final. No "or", no "to be decided".
- **Plan**: numbered steps naming files and symbols, including generated files and the commands
  that produce them (`translateArb`, `flutter gen-l10n`), existing data and whether it migrates,
  tests to change, and the regression test that would have caught the bug — driven the way the
  user drives it, not by calling the callback.
- **Not in this issue**: what is deliberately left alone, and which issue owns it.
- **Done when**: the gate (`build-verify`), docs and the `ROADMAP.md` line.

A long list (hundreds of texts) goes into comments on the issue, complete, one line per item with
its final wording; the body says where it is. File with `gh issue create -R haumacher/valbum2
--body-file` from the scratchpad, then read the issue back once.

## 6. Report

Close each issue with a short report: the link, what it contains beyond the obvious, and every
decision taken alone, each in one line the user can veto by naming it. Then go on to the next
topic.
