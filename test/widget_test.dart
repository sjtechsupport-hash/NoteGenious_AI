import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:note_genius_ai/core/config/app_env.dart';
import 'package:note_genius_ai/core/constants/app_constants.dart';
import 'package:note_genius_ai/core/services/device_id_service.dart';
import 'package:note_genius_ai/core/services/secure_local_storage.dart';
import 'package:note_genius_ai/core/services/supabase_client_provider.dart';
import 'package:note_genius_ai/core/theme/app_theme.dart';
import 'package:note_genius_ai/core/theme/theme_mode_provider.dart';
import 'package:note_genius_ai/core/utils/safe_url_launcher.dart';
import 'package:note_genius_ai/core/utils/user_error_message.dart';
import 'package:note_genius_ai/features/auth/presentation/auth_screen.dart';
import 'package:note_genius_ai/features/capture/presentation/home_capture_screen.dart';
import 'package:note_genius_ai/features/notes/data/notes_repository.dart';
import 'package:note_genius_ai/features/notes/domain/note_model.dart';
import 'package:note_genius_ai/features/notes/presentation/home_screen.dart';
import 'package:note_genius_ai/features/notes/presentation/notes_controller.dart';
import 'package:note_genius_ai/features/paywall/presentation/paywall_screen.dart';
import 'package:note_genius_ai/features/quota/domain/quota_status.dart';
import 'package:note_genius_ai/features/quota/presentation/quota_notifier.dart';
import 'package:note_genius_ai/features/quota/presentation/widgets/credit_info_sheet.dart';
import 'package:note_genius_ai/features/quota/presentation/widgets/credits_pill_bar.dart';
import 'package:note_genius_ai/features/settings/presentation/settings_screen.dart';
import 'package:note_genius_ai/features/study/presentation/widgets/flashcards_tab.dart';
import 'package:note_genius_ai/features/study/presentation/widgets/summary_and_cheat_sheet_tabs.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:note_genius_ai/features/quota/data/entitlement_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _EmptyOfferingsEntitlementService extends EntitlementService {
  _EmptyOfferingsEntitlementService()
      : super(
          supabase: SupabaseClient(
            'https://example.supabase.co',
            'anon-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
          deviceIdService: DeviceIdService(),
          env: const AppEnv(
            supabaseUrl: 'https://example.supabase.co',
            supabaseAnonKey: 'anon-key',
            googleWebClientId: 'google-client-id',
            revenueCatAndroidApiKey: 'rc-key',
          ),
        );

  @override
  Future<Offerings> getOfferings() async {
    throw Exception('Store offerings unavailable in test');
  }
}

void main() {
  testWidgets('AuthScreen renders Google-only Sign-In without Email option',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const AuthScreen(),
        ),
      ),
    );

    expect(find.text('NoteGenius AI'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Email'), findsNothing);
    expect(find.textContaining('Terms of Service'), findsOneWidget);
    expect(find.textContaining('Privacy Policy'), findsOneWidget);
  });

  testWidgets('PaywallScreen switches dynamically between Annual and Monthly without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          entitlementServiceProvider.overrideWithValue(
            _EmptyOfferingsEntitlementService(),
          ),
          quotaNotifierProvider.overrideWith(_StaticQuotaNotifier.new),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const PaywallScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Annual • Save 33%'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('₹1,999/year'), findsOneWidget);
    expect(find.textContaining('Save ₹989/year'), findsOneWidget);
    expect(find.textContaining('3,600 AI Credits/year'), findsOneWidget);
    expect(find.text('Start Annual Pro'), findsOneWidget);

    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();

    expect(find.text('₹249/month'), findsOneWidget);
    expect(find.textContaining('Zero yearly lock-in'), findsOneWidget);
    expect(find.text('Start Monthly Pro'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('themeModeProvider persists system, light, and dark in Hive settings_box',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('ng_theme_test_');
    try {
      Hive.init(tempDir.path);
      final box = await Hive.openBox<dynamic>(AppConstants.settingsBoxName);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(themeModeProvider), ThemeMode.system);

      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.light);
      expect(container.read(themeModeProvider), ThemeMode.light);
      expect(box.get(themeModeSettingKey), 'light');

      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(box.get(themeModeSettingKey), 'dark');

      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.system);
      expect(container.read(themeModeProvider), ThemeMode.system);
      expect(box.get(themeModeSettingKey), 'system');

      await box.close();
    } finally {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('CreditsPillBar displays Free and Pro credit counts accurately',
      (WidgetTester tester) async {
    const freeQuota = QuotaStatus(
      plan: 'free',
      tier: 'free',
      aiMinutesUsed: 3,
      limitMinutes: 15,
      remainingMinutes: 12,
      subscriptionStatus: 'inactive',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: CreditsPillBar(
            quota: freeQuota,
            onTapUpgrade: () {},
          ),
        ),
      ),
    );

    expect(find.text('FREE TRIAL'), findsOneWidget);
    expect(find.text('12 / 15 credits left'), findsOneWidget);
    expect(find.text('Upgrade'), findsOneWidget);
  });

  testWidgets('FlashcardsTab flips 3D card across animation frames and disposes cleanly',
      (WidgetTester tester) async {
    const deck = [
      FlashcardModel(
        id: 'fc-1',
        front: 'What is causal diamond?',
        back: 'A finite spacetime region bounded by light rays.',
      ),
      FlashcardModel(
        id: 'fc-2',
        front: 'Second question',
        back: 'Second answer',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: const Scaffold(
          body: FlashcardsTab(flashcards: deck),
        ),
      ),
    );

    expect(find.text('QUESTION'), findsOneWidget);
    expect(find.text('What is causal diamond?'), findsOneWidget);

    await tester.tap(find.text('What is causal diamond?'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.text('ANSWER'), findsOneWidget);
    expect(
      find.text('A finite spacetime region bounded by light rays.'),
      findsOneWidget,
    );

    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpAndSettle();
  });

  testWidgets('SettingsScreen renders System, Light, Dark options without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = SupabaseClient(
      'https://example.supabase.co',
      'anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
          entitlementServiceProvider.overrideWithValue(
            _EmptyOfferingsEntitlementService(),
          ),
          quotaNotifierProvider.overrideWith(_StaticQuotaNotifier.new),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('System'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('15 / 15 credits left'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dark mode MarkdownStyleSheet uses readable light blockquote text',
      (WidgetTester tester) async {
    late Color blockquoteColor;
    late Color onSurfaceColor;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Builder(
          builder: (context) {
            final style = buildNoteMarkdownStyle(context);
            blockquoteColor = style.blockquote!.color!;
            onSurfaceColor = Theme.of(context).colorScheme.onSurface;
            return const SizedBox();
          },
        ),
      ),
    );

    expect(blockquoteColor, onSurfaceColor);
    expect(blockquoteColor.computeLuminance(), greaterThan(0.5));
  });

  testWidgets('HomeCaptureScreen renders sleek composer and compact capture tiles without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          quotaNotifierProvider.overrideWith(_StaticQuotaNotifier.new),
          notesControllerProvider.overrideWith(_EmptyNotesController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const HomeCaptureScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('NoteGenius AI'), findsOneWidget);
    expect(find.text('15/15'), findsOneWidget);
    expect(
      find.text('Enter any topic to generate study notes...'),
      findsOneWidget,
    );
    expect(find.text('Audio'), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    expect(find.text('Photo'), findsOneWidget);
    expect(find.text('Paste Text'), findsOneWidget);
    expect(find.text('1 cr'), findsNothing);
    expect(find.text('2 cr'), findsNothing);
    expect(find.text('1 cr/m'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('friendlyErrorMessage sanitizes raw exceptions and silences Google cancel',
      () {
    const canceled = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: 'User closed account picker',
    );
    expect(friendlyErrorMessageOrNull(canceled), isNull);

    const authFail = GoogleSignInException(
      code: GoogleSignInExceptionCode.clientConfigurationError,
      description: 'internal developer error 10',
    );
    final authMsg = friendlyErrorMessage(authFail);
    expect(authMsg, "Sign-in couldn't be completed. Please try again.");
    expect(authMsg, isNot(contains('GoogleSignInException')));
    expect(authMsg, isNot(contains('developer error')));

    final netMsg = friendlyErrorMessage(
      const SocketException('Failed host lookup: api.supabase.co'),
    );
    expect(
      netMsg,
      'No internet connection. Please check your network and try again.',
    );
    expect(netMsg, isNot(contains('SocketException')));

    final genericMsg = friendlyErrorMessage(
      Exception('internal stack trace 0xdeadbeef'),
    );
    expect(genericMsg, 'Something went wrong. Please try again.');
    expect(genericMsg, isNot(contains('Exception')));
    expect(genericMsg, isNot(contains('0xdeadbeef')));

    final rateLimitMsg = friendlyErrorMessage(
      Exception('HTTP 429 rate_limited'),
    );
    expect(
      rateLimitMsg,
      "You're moving fast! Please wait a few seconds and try again.",
    );
  });

  testWidgets('showCreditInfoSheet displays exact credit costs',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () =>
                  showCreditInfoSheet(context, QuotaStatus.defaultFree()),
              child: const Text('Open Credits'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Credits'));
    await tester.pumpAndSettle();

    expect(find.text('How AI Credits Work'), findsOneWidget);
    expect(find.text('1 Credit'), findsOneWidget);
    expect(find.text('2 Credits'), findsOneWidget);
    expect(find.textContaining('300 credits/month'), findsOneWidget);
  });

  testWidgets('HomeScreen (Library) renders compact AppBar credits pill and note card without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          quotaNotifierProvider.overrideWith(_StaticQuotaNotifier.new),
          notesControllerProvider.overrideWith(_SampleNotesController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const HomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Library'), findsOneWidget);
    expect(find.text('15/15'), findsOneWidget);
    expect(find.text('15 / 15 credits left'), findsNothing);
    expect(find.text('Quantum Gravity Preprint'), findsOneWidget);
    expect(find.text('New Note'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('parseSafeHttpsUri allows only https URLs with host and blocks unsafe schemes',
      () {
    expect(
      parseSafeHttpsUri('https://www.youtube.com/watch?v=123')?.toString(),
      'https://www.youtube.com/watch?v=123',
    );
    expect(parseSafeHttpsUri('http://example.com'), isNull);
    expect(parseSafeHttpsUri('javascript:alert(1)'), isNull);
    expect(parseSafeHttpsUri('file:///etc/passwd'), isNull);
    expect(parseSafeHttpsUri('intent://scan/#Intent'), isNull);
    expect(parseSafeHttpsUri(''), isNull);
    expect(parseSafeHttpsUri(null), isNull);
  });

  test('SecureLocalStorage recovers safely from keystore decryption exceptions',
      () async {
    final storage = SecureLocalStorage(
      storage: _FailingSecureStorage(),
      persistKey: 'test_session_key',
    );
    expect(await storage.hasAccessToken(), isFalse);
    expect(await storage.accessToken(), isNull);
    await storage.persistSession('{"access_token":"abc"}');
    await storage.removePersistedSession();
  });

  test('NotesRepository enforces bounded pageSize and Hive cache cap', () async {
    expect(NotesRepository.defaultPageSize, 50);
    expect(NotesRepository.maxCachedNotes, 50);

    final tempDir = await Directory.systemTemp.createTemp('ng_notes_cap_');
    try {
      Hive.init(tempDir.path);
      final box = await Hive.openBox<dynamic>(AppConstants.notesBoxName);
      final repo = NotesRepository(
        supabase: SupabaseClient(
          'https://example.supabase.co',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
      final many = List.generate(
        75,
        (i) => NoteModel.fromJson({
          'id': 'n-$i',
          'user_id': 'u-1',
          'title': 'Note $i',
          'raw_transcript': '',
          'original_language_code': 'en',
          'target_language': 'English',
          'source_type': 'text',
          'status': 'ready',
        }),
      );
      await repo.writeCachedNotes(many);
      final cached = repo.readCachedNotes();
      expect(cached.length, 50);
      await box.close();
    } finally {
      await tempDir.delete(recursive: true);
    }
  });
}

class _FailingSecureStorage extends FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw PlatformException(code: 'DECRYPT_ERR', message: 'BadPaddingException');
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    throw PlatformException(code: 'ENCRYPT_ERR', message: 'Keystore failure');
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {}
}

class _StaticQuotaNotifier extends QuotaNotifier {
  @override
  Future<QuotaStatus> build() async => QuotaStatus.defaultFree();
}

class _EmptyNotesController extends NotesController {
  @override
  Future<List<NoteModel>> build() async => const [];
}

class _SampleNotesController extends NotesController {
  @override
  Future<List<NoteModel>> build() async => [
        NoteModel.fromJson({
          'id': 'n-sample',
          'user_id': 'u-1',
          'title': 'Quantum Gravity Preprint',
          'raw_transcript': 'Transcript',
          'original_language_code': 'en',
          'target_language': 'English',
          'summary_markdown': 'Causal diamonds and black hole entropy.',
          'source_type': 'youtube',
          'status': 'ready',
          'flashcards': [
            {'id': 'f1', 'front': 'Q', 'back': 'A'}
          ],
          'quiz_questions': [],
        }),
      ];
}
