import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/settings_provider.dart';

/// Bilingual UI strings (English & বাংলা) switched cleanly via Settings.
class ScenixStrings {
  const ScenixStrings._(this.isBn);

  final bool isBn;

  static ScenixStrings fromCode(String code) =>
      ScenixStrings._(code.toLowerCase() == 'bn');

  static ScenixStrings of(BuildContext context) {
    try {
      final code = context.watch<SettingsProvider>().settings.uiLanguage;
      return fromCode(code);
    } catch (_) {
      return const ScenixStrings._(false);
    }
  }

  String get navHome => isBn ? 'হোম' : 'Home';
  String get navMovies => isBn ? 'মুভি' : 'Movies';
  String get navSeries => isBn ? 'সিরিজ' : 'Series';
  String get navAnime => isBn ? 'অ্যানিমে' : 'Anime';
  String get navLiveTv => isBn ? 'লাইভ টিভি' : 'Live TV';
  String get navLibrary => isBn ? 'লাইব্রেরি' : 'Library';
  String get navServers => isBn ? 'সার্ভার' : 'Servers';

  String get topTrendingTitle =>
      isBn ? 'আপনার ISP-তে শীর্ষ ১০ ট্রেন্ডিং' : 'Top 10 Trending on Your ISP';
  String get recentlyAddedTitle =>
      isBn ? 'সাম্প্রতিক যুক্ত কনটেন্ট' : 'Recently Added';
  String get dubbedHighlightsTitle =>
      isBn ? 'ডাবড ও ডুয়াল অডিও' : 'Dubbed & Dual Audio';
  String get continueWatchingTitle =>
      isBn ? 'যেখান থেকে শেষ করেছিলেন' : 'Continue Watching';
  String get tvSeriesTitle => isBn ? 'টিভি সিরিজ' : 'TV Series';
  String get animeTitle => isBn ? 'অ্যানিমে' : 'Anime';
  String get watchlistTitle => isBn ? 'আমার ওয়াচলিস্ট' : 'My Watchlist';

  String get settingsTitle => isBn ? 'সেটিংস' : 'Settings';
  String get appearanceTitle =>
      isBn ? 'থিম ও অ্যাপিয়ারেন্স' : 'Appearance & Theme';
  String get themeAutoLabel => isBn ? 'সিস্টেম (অটো)' : 'System (Auto)';
  String get themeDarkLabel =>
      isBn ? 'ডার্ক (ব্ল্যাক ও ক্রিমসন)' : 'Dark (Black & Crimson)';
  String get themeLightLabel =>
      isBn ? 'লাইট (হোয়াইট ও ক্রিমসন)' : 'Light (White & Crimson)';
  String get appLanguageTitle =>
      isBn ? 'অ্যাপের ভাষা (App Language)' : 'App Language';
  String get subtitlePrefTitle =>
      isBn ? 'ডিফল্ট অনলাইন সাবটাইটেল ভাষা' : 'Default Online Subtitle Language';
  String get liveTvHubTitle =>
      isBn ? 'লাইভ টিভি ও IPTV হাব' : 'Live TV & IPTV Hub';
  String get libraryHubTitle =>
      isBn ? 'আমার লাইব্রেরি ও ডাউনলোড' : 'My Library & Downloads';

  String get updatesTitle =>
      isBn ? 'অ্যাপ আপডেট ও ভার্সন' : 'App Updates & Version';
  String get checkForUpdates =>
      isBn ? 'আপডেট চেক করুন' : 'Check for Updates';
  String get updateAvailableTitle =>
      isBn ? 'নতুন আপডেট পাওয়া গেছে' : 'New Update Available';
  String get upToDateTitle =>
      isBn ? 'সর্বশেষ ভার্সন চালু আছে' : 'You Are Up to Date';
  String get downloadUpdate =>
      isBn ? 'আপডেট ডাউনলোড করুন' : 'Download Update';
  String get updateNow => isBn ? 'এখনই আপডেট করুন' : 'Update Now';
  String get skipVersion => isBn ? 'এই ভার্সন বাদ দিন' : 'Skip This Version';
  String get cancelLabel => isBn ? 'বাতিল' : 'Cancel';
  String get later => isBn ? 'পরে দেখব' : 'Later';
  String get backupRestoreTitle =>
      isBn ? 'ব্যাকআপ ও রিস্টোর (.json)' : 'Backup & Restore (.json)';
  String get deviceSyncTitle =>
      isBn ? 'ডিভাইস সিঙ্ক (QR ও কোড)' : 'Device Sync (QR & Code)';
  String get shareThisDevice =>
      isBn ? 'এই ডিভাইস শেয়ার করুন' : 'Share This Device';
  String get receiveSync =>
      isBn ? 'অন্য ডিভাইস থেকে নিন' : 'Receive Sync';
  String get scanQrCode =>
      isBn ? 'QR কোড স্ক্যান করুন' : 'Scan QR Code';
}
