import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/download_tile_state.dart';

DownloadItem item(DownloadStatus status) => DownloadItem(
      key: 'k',
      animeTitle: 'A',
      animeDetailUrl: '/a',
      posterUrl: '',
      episodeTitle: 'Episode 1',
      episodeLink: '/episode/a-1x1',
      season: 1,
      episodeNumber: 1,
      resolution: '720p',
      audioName: '',
      audioLang: '',
      totalBytes: 0,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: status,
      createdAt: DateTime(2026),
    );

DownloadTileState s({
  bool preparing = false,
  DownloadItem? it,
  double progress = 0,
  bool downloadable = true,
}) =>
    downloadTileState(
      preparing: preparing,
      item: it,
      progress: progress,
      downloadable: downloadable,
    );

void main() {
  test('preparing wins over everything', () {
    final r = s(preparing: true, it: item(DownloadStatus.done));
    expect(r.icon, Icons.hourglass_top_rounded);
    expect(r.label, 'Preparing');
    expect(r.active, isTrue);
    expect(r.tone, DownloadTone.normal);
    expect(r.caption, isNull);
  });

  test('done reads Saved', () {
    final r = s(it: item(DownloadStatus.done));
    expect(r.icon, Icons.download_done_rounded);
    expect(r.label, 'Saved');
    expect(r.active, isFalse);
    expect(r.tone, DownloadTone.normal);
  });

  test('downloading shows the percentage and the progress', () {
    final r = s(it: item(DownloadStatus.downloading), progress: 0.45);
    expect(r.icon, Icons.downloading_rounded);
    expect(r.label, '45%');
    expect(r.progress, 0.45);
    expect(r.active, isTrue);
  });

  test('downloading at 0 is indeterminate', () {
    final r = s(it: item(DownloadStatus.downloading));
    expect(r.label, '0%');
    expect(r.progress, isNull);
    expect(r.active, isTrue);
  });

  test('fetching and queued', () {
    final f = s(it: item(DownloadStatus.fetching));
    expect(f.label, 'Preparing');
    expect(f.active, isTrue);
    final q = s(it: item(DownloadStatus.queued));
    expect(q.label, 'Queued');
    expect(q.active, isTrue);
  });

  test('paused', () {
    final r = s(it: item(DownloadStatus.paused));
    expect(r.icon, Icons.download_rounded);
    expect(r.label, 'Paused');
    expect(r.active, isFalse);
  });

  test('failed is a danger Retry', () {
    final r = s(it: item(DownloadStatus.failed));
    expect(r.icon, Icons.refresh_rounded);
    expect(r.label, 'Retry');
    expect(r.tone, DownloadTone.danger);
  });

  test('not downloadable is muted, with the explanation as caption', () {
    final r = s(downloadable: false);
    expect(r.icon, Icons.file_download_off_rounded);
    expect(r.label, 'Unavailable');
    expect(r.tone, DownloadTone.muted);
    expect(r.caption, 'Download not available on this server');
  });

  test('an existing item beats not downloadable', () {
    expect(
        s(downloadable: false, it: item(DownloadStatus.done)).label, 'Saved');
  });

  test('idle is a plain Download: no count of what is left, no daily limit',
      () {
    final r = s();
    expect(r.icon, Icons.download_rounded);
    expect(r.label, 'Download');
    expect(r.caption, isNull);
    expect(r.tone, DownloadTone.normal);
    expect(r.active, isFalse);
  });
}
