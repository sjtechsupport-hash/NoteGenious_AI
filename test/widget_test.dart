import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_genius_ai/core/theme/app_theme.dart';
import 'package:note_genius_ai/features/auth/presentation/auth_screen.dart';
import 'package:note_genius_ai/features/quota/domain/quota_status.dart';
import 'package:note_genius_ai/features/quota/presentation/widgets/credits_pill_bar.dart';

void main() {
  testWidgets('AuthScreen renders Google Sign-In, Email fallback, and legal links',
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
    expect(find.text('Continue with Email'), findsOneWidget);
    expect(find.textContaining('Terms of Service'), findsOneWidget);

    await tester.tap(find.text('Continue with Email'));
    await tester.pumpAndSettle();

    expect(find.text('Email Sign-In'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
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
}
