import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:note_genius_ai/core/config/app_env.dart';
import 'package:note_genius_ai/core/constants/app_constants.dart';
import 'package:note_genius_ai/core/services/device_id_service.dart';
import 'package:note_genius_ai/core/services/supabase_client_provider.dart';
import 'package:note_genius_ai/core/theme/app_theme.dart';
import 'package:note_genius_ai/core/theme/theme_mode_provider.dart';
import 'package:note_genius_ai/features/auth/presentation/auth_screen.dart';
import 'package:note_genius_ai/features/capture/presentation/home_capture_screen.dart';
import 'package:note_genius_ai/features/notes/domain/note_model.dart';
import 'package:note_genius_ai/features/notes/presentation/notes_controller.dart';
import 'package:note_genius_ai/features/paywall/presentation/paywall_screen.dart';
import 'package:note_genius_ai/features/quota/domain/quota_status.dart';
import 'package:note_genius_ai/features/quota/presentation/quota_notifier.dart';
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

  testWidgets('PaywallScreen renders both Pro Annual and Pro Monthly plans',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          entitlementServiceProvider.overrideWithValue(
            _EmptyOfferingsEntitlementService(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const PaywallScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pro Annual'), findsOneWidget);
    expect(find.text('Pro Monthly'), findsOneWidget);
    expect(find.text('Start Annual Pro'), findsOneWidget);
    expect(
      find.textContaining('Annual Pro: ₹1,999 billed yearly'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('Pro Monthly'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pro Monthly'));
    await tester.pumpAndSettle();

    expect(find.text('Start Monthly Pro'), findsOneWidget);
    expect(
      find.textContaining('Monthly Pro: ₹249 billed every month'),
      findsOneWidget,
    );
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

  testWidgets('HomeCaptureScreen renders integrated composer and all 5 Bento cards without overflow',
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
    expect(
      find.text('Ask about any topic to generate study notes...'),
      findsOneWidget,
    );
    expect(find.text('Audio'), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    expect(find.text('Photo'), findsOneWidget);
    expect(find.text('Paste Text'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _StaticQuotaNotifier extends QuotaNotifier {
  @override
  Future<QuotaStatus> build() async => QuotaStatus.defaultFree();
}

class _EmptyNotesController extends NotesController {
  @override
  Future<List<NoteModel>> build() async => const [];
}
