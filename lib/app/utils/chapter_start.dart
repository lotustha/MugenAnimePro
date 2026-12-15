/// The rewarded-ad gate in front of a manga chapter, and the order of the
/// steps that open one.
///
/// The same rule as an episode (`unlockPromptDue` / `episodeGateFor` in
/// up_next_offer.dart, ordering from episode_start.dart), with no GetX, no
/// navigator and no ad SDK so it is tested on its own
/// (test/chapter_start_test.dart):
///
///   * a VIP (`adsEnabled == false`) and anyone inside the shared 45-minute
///     ad-free window open chapters freely -- the window is the same one an
///     anime video buys, and a video watched here buys anime too;
///   * a free reader outside the window is offered "watch a short video" or
///     "go VIP" when they open a chapter;
///   * a chapter that opens by itself (the reader's auto-advance) never raises
///     the dialog: it waits for a tap, as the up-next countdown does;
///   * the chapter's pages are checked FIRST, and the ad is asked for only
///     when there is something to read (the 2026-12-13 episode lesson);
///   * the gate sits in front of the reader only. Once a chapter is open it is
///     read to the end even if the window lapses on the way; the next chapter
///     meets the gate.
library;

import 'dart:async';

/// What the gate does with a chapter that is about to open.
enum ChapterGate {
  /// Nothing to unlock: the reader opens.
  open,

  /// The unlock dialog. Only ever in answer to a tap.
  prompt,

  /// An automatic open (auto-advance) met a gate that would prompt: nothing
  /// opens and nothing is asked; the reader's end card waits for a tap.
  waitForTap,
}

/// The gate's answer. The rule is `unlockPromptDue` without the watch-party
/// pass (there is no manga party).
ChapterGate chapterGateFor({
  required bool adsEnabled,
  required bool adFreeNow,
  required bool automatic,
}) {
  if (!adsEnabled || adFreeNow) return ChapterGate.open;
  return automatic ? ChapterGate.waitForTap : ChapterGate.prompt;
}

/// "Ch 12" for the dialog's header, from a chapter title such as
/// "Chapter 12"; the title itself when it carries no number.
String chapterUnlockLabel(String chapterTitle) {
  final m = RegExp(r'\d+(\.\d+)?').firstMatch(chapterTitle);
  return m == null ? chapterTitle : 'Ch ${m.group(0)}';
}

enum ChapterStartOutcome {
  /// The reader was opened.
  opened,

  /// The chapter has no pages (or they could not be fetched); no ad was asked
  /// for and no reader was opened.
  unavailable,

  /// The reader turned the unlock down. Nothing changed.
  declined,

  /// An automatic open was held back for a tap ([ChapterGate.waitForTap]).
  waiting,

  /// The reader left (or cancelled the check) while this was in flight.
  abandoned,
}

/// Runs one chapter open, in order.
///
/// * [hasPages] fetches (or, for a downloaded chapter, lists) the pages; true
///   when there is at least one. Only called for [ChapterGate.prompt]: a
///   reader who owes nothing gets the reader at once, which loads its own
///   pages exactly as it always did.
/// * [unlock] is the rewarded-ad gate; true once the chapter may open.
/// * [open] pushes the reader. The only step that records anything (the last
///   chapter, the resume point), so a declined chapter leaves no trace.
/// * [unavailable] says the chapter could not be loaded. The reader is NOT
///   opened for it: its own Retry would then load the pages without the gate.
/// * [stillWanted] is false once the place that asked has gone (the reader
///   that was advancing was closed, the check was cancelled).
Future<ChapterStartOutcome> runChapterStart({
  required ChapterGate gate,
  required Future<bool> Function() hasPages,
  required Future<bool> Function() unlock,
  required FutureOr<void> Function() open,
  required FutureOr<void> Function() unavailable,
  bool Function()? stillWanted,
}) async {
  bool wanted() => stillWanted?.call() ?? true;

  switch (gate) {
    case ChapterGate.waitForTap:
      return ChapterStartOutcome.waiting;

    case ChapterGate.open:
      await open();
      return ChapterStartOutcome.opened;

    case ChapterGate.prompt:
      final readable = await hasPages();
      if (!wanted()) return ChapterStartOutcome.abandoned;
      if (!readable) {
        // No ad for nothing.
        await unavailable();
        return ChapterStartOutcome.unavailable;
      }
      if (!await unlock()) return ChapterStartOutcome.declined;
      // The gate is a dialog, a rewarded video and possibly the VIP page.
      if (!wanted()) return ChapterStartOutcome.abandoned;
      await open();
      return ChapterStartOutcome.opened;
  }
}
