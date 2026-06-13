import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'features/splash/splash_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/home/home_screen.dart';
import 'features/auth/signup_screen.dart';
import 'features/auth/welcome_screen.dart';
import 'features/auth/forgot_password_screen.dart';
import 'features/auth/verify_email_screen.dart';
import 'features/auth/profile_setup_screen.dart';
import 'features/home/therapist_list_screen.dart';
import 'features/home/therapist_detail_screen.dart';
import 'features/home/allspecs_screen.dart';
import 'features/booking/booking_screen.dart';
import 'features/booking/booking_confirmation_screen.dart';
import 'features/booking/booking_history_screen.dart';
import 'features/booking/reschedule_booking_screen.dart';
import 'features/chat/chat_list_screen.dart';
import 'features/chat/chat_detail_screen.dart';
import 'features/chat/video_call_screen.dart';
import 'features/chat/voice_call_screen.dart';
import 'features/chat/incoming_call_screen.dart'; // NEW
import 'features/profile/user_profile_screen.dart';
import 'features/profile/edit_profile_screen.dart';
import 'features/profile/payment_methods_screen.dart';
import 'features/profile/settings_screen.dart';
import 'features/therapists/my_clients_screen.dart';
import 'features/therapists/schedule_management_screen.dart';
import 'features/therapists/earnings_screen.dart';
import 'features/therapists/therapist_profile_edit_screen.dart';
import 'features/auth/therapist_profile_setup_screen.dart';
import 'features/checkout/checkout_screen.dart';

class AppRouter {
  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case '/':
        return _fade(const SplashScreen(), settings: settings);

      case '/onboarding':
        return _fade(const _StubPage(title: 'Onboarding (stub)'), settings: settings);

      case '/login':
        return _fade(const LoginScreen(), settings: settings);

      case '/home':
        return _fade(const HomeScreen(), settings: settings);

      case '/signup':
        return _fade(const SignupScreen(), settings: settings);

      case '/welcome':
        return _fade(const WelcomeScreen(), settings: settings);

      case '/forgot-password':
        return _fade(const ForgotPasswordScreen(), settings: settings);

      case '/verify-email': {
        final email = settings.arguments is String ? settings.arguments as String : null;
        return _fade(VerifyEmailScreen(email: email), settings: settings);
      }

      case '/profile-setup':
        return _fade(const ProfileSetupScreen(), settings: settings);

      case '/therapist-list':
        return _fade(const TherapistListScreen(), settings: settings);

      case '/therapist-detail':
      case '/therapist':
        return _fade(const TherapistDetailScreen(), settings: settings);

      case '/allSpecs':
        return _fade(const AllSpecsScreen(), settings: settings);

      case '/booking':
        return _fade(const BookingScreen(), settings: settings);

      case '/booking-confirmation':
        return _fade(const BookingConfirmationScreen(), settings: settings);

      case '/booking-history':
        return _fade(const BookingHistoryScreen(), settings: settings);

      case '/reschedule-booking':
        return _fade(const RescheduleBookingScreen(), settings: settings);

      case '/chats':
        return _fade(const ChatListScreen(), settings: settings);

      case '/chat-detail':
        return _fade(const ChatDetailScreen(), settings: settings);

    // NEW: full-screen incoming call UI
      case '/incoming-call':
        return MaterialPageRoute(
          builder: (_) => const IncomingCallScreen(),
          settings: settings,
          fullscreenDialog: true,
        );

      case '/video-call': {
        final raw = settings.arguments;
        final args = (raw is Map)
            ? Map<String, dynamic>.from(raw as Map)
            : <String, dynamic>{};

        if (kDebugMode) {
          args.putIfAbsent('name', () => 'Test Video');
          args.putIfAbsent('callId', () => 'mytherapist');
          args.putIfAbsent('agoraChannelId', () => 'mytherapist');
          args.putIfAbsent('rtcToken', () => '007eJxTYEiUmnxicd29D4G8SZU3JQ0CFDLyWYPc5kZduBt+3utolLYCg6mxiZGpRYqxpXmKqUlqmnFSoqmBpYFhsplxmpFJionF+cjFGQ2BjAxXp5cwMjJAIIjPzZBbWZKRWpRYkFlcwsAAAMVOIVs=');
        }
        final mergedSettings = RouteSettings(name: settings.name, arguments: args);
        return MaterialPageRoute(
          builder: (_) => const VideoCallScreen(),
          settings: mergedSettings,
        );
      }

      case '/voice-call': {
        final raw = settings.arguments;
        final args = (raw is Map)
            ? Map<String, dynamic>.from(raw as Map)
            : <String, dynamic>{};

        if (kDebugMode) {
          args.putIfAbsent('name', () => 'Test Call');
          args.putIfAbsent('callId', () => 'mytherapist');
          args.putIfAbsent('rtcToken', () => '007eJxTYEiUmnxicd29D4G8SZU3JQ0CFDLyWYPc5kZduBt+3utolLYCg6mxiZGpRYqxpXmKqUlqmnFSoqmBpYFhsplxmpFJionF+cjFGQ2BjAxXp5cwMjJAIIjPzZBbWZKRWpRYkFlcwsAAAMVOIVs=');
        }
        final mergedSettings = RouteSettings(name: settings.name, arguments: args);
        return MaterialPageRoute(
          builder: (_) => const VoiceCallScreen(),
          settings: mergedSettings,
        );
      }

      case '/user-profile':
        return _fade(const UserProfileScreen(), settings: settings);

      case '/edit-profile':
        return _fade(const EditProfileScreen(), settings: settings);

      case '/payment-methods':
        return _fade(const PaymentMethodsScreen(), settings: settings);

      case '/settings':
        return _fade(const SettingsScreen(), settings: settings);

      case '/my-clients':
        return _fade(const MyClientsScreen(), settings: settings);

      case '/schedule-management':
        return _fade(const ScheduleManagementScreen(), settings: settings);

      case '/earnings':
        return _fade(const EarningsScreen(), settings: settings);

      case '/therapist-profile-edit':
        return _fade(const TherapistProfileEditScreen(), settings: settings);

      case '/therapist-profile-setup':
        return _fade(const TherapistProfileSetupScreen(), settings: settings);

      case '/checkout':
        return _fade(const CheckoutScreen(), settings: settings);

      default:
        return _fade(const _StubPage(title: 'Route not found'), settings: settings);
    }
  }

  static PageRouteBuilder _fade(Widget page, {RouteSettings? settings}) {
    return PageRouteBuilder(
      settings: settings,
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, anim, __, child) =>
          FadeTransition(opacity: anim, child: child),
      transitionDuration: const Duration(milliseconds: 220),
    );
  }
}

class _StubPage extends StatelessWidget {
  final String title;
  const _StubPage({required this.title, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: const SizedBox.shrink(),
    );
  }
}
