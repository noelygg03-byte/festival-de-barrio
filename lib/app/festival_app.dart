import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/auth/auth_link_error.dart';
import '../features/admin/admin_page.dart';
import '../features/admin/admin_repository.dart';
import '../features/auth/auth_page.dart';
import '../features/editions/editions_page.dart';
import '../shared/design/tokens.dart';
import '../shared/setup_page.dart';
import 'splash_page.dart';

class FestivalApp extends StatelessWidget {
  const FestivalApp({
    required this.configured,
    this.showSplash = true,
    super.key,
  });
  final bool configured;

  /// Los tests la desactivan para ir directos a la primera pantalla.
  final bool showSplash;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF087F4E);
    final Widget home = configured ? const _SessionGate() : const SetupPage();
    return MaterialApp(
      title: 'Festival de Barrio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: GoogleFonts.nunito().fontFamily,
        textTheme: const TextTheme(
          headlineSmall: TextStyle(
            fontWeight: FontWeight.w800,
            color: Color(0xFF10251D),
          ),
          headlineMedium: TextStyle(fontWeight: FontWeight.w800),
          titleLarge: TextStyle(
            fontWeight: FontWeight.w800,
            color: Color(0xFF10251D),
          ),
          titleMedium: TextStyle(
            fontWeight: FontWeight.w700,
            color: Color(0xFF10251D),
          ),
          bodyLarge: TextStyle(fontWeight: FontWeight.w400),
          bodyMedium: TextStyle(fontWeight: FontWeight.w400),
          bodySmall: TextStyle(fontWeight: FontWeight.w500),
          labelLarge: TextStyle(fontWeight: FontWeight.w700),
          labelMedium: TextStyle(fontWeight: FontWeight.w600),
          labelSmall: TextStyle(fontWeight: FontWeight.w600),
        ),
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFFFFCF4),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFFFFCF4),
          foregroundColor: Color(0xFF10251D),
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFFE7EAE5)),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
          ),
        ),
        // Campos: relleno verde muy suave, borde fino y, al escribir, borde
        // verde grueso con la etiqueta en verde.
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppColors.field,
          hoverColor: const Color(0xFFEAF2E6),
          border: _fieldBorder(AppColors.fieldBorder),
          enabledBorder: _fieldBorder(AppColors.fieldBorder),
          disabledBorder: _fieldBorder(const Color(0xFFE8ECE6)),
          focusedBorder: _fieldBorder(AppColors.green, width: 2),
          errorBorder: _fieldBorder(AppColors.danger),
          focusedErrorBorder: _fieldBorder(AppColors.danger, width: 2),
          labelStyle: const TextStyle(
            color: AppColors.inkSoft,
            fontWeight: FontWeight.w600,
          ),
          floatingLabelStyle: WidgetStateTextStyle.resolveWith(
            (states) => TextStyle(
              color: states.contains(WidgetState.error)
                  ? AppColors.danger
                  : states.contains(WidgetState.focused)
                  ? AppColors.green
                  : AppColors.inkSoft,
              fontWeight: FontWeight.w800,
            ),
          ),
          hintStyle: const TextStyle(color: Color(0xFF7D8A82)),
          errorStyle: const TextStyle(fontWeight: FontWeight.w600),
          prefixIconColor: WidgetStateColor.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? AppColors.green
                : AppColors.inkSoft,
          ),
          suffixIconColor: AppColors.inkSoft,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 16,
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          titleTextStyle: const TextStyle(
            color: AppColors.ink,
            fontSize: 21,
            fontWeight: FontWeight.w900,
          ),
        ),
        datePickerTheme: DatePickerThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          headerBackgroundColor: AppColors.green,
          headerForegroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          todayBorder: const BorderSide(color: AppColors.green, width: 1.5),
        ),
        timePickerTheme: TimePickerThemeData(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          dialBackgroundColor: AppColors.field,
          hourMinuteColor: AppColors.field,
        ),
        dropdownMenuTheme: const DropdownMenuThemeData(
          menuStyle: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(Colors.white),
            surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.greenDeep,
            minimumSize: const Size(48, 46),
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        // Avisos (SnackBar): tarjeta verde oscuro flotante, con la letra de
        // la app en crema y esquinas redondeadas como el resto de tarjetas.
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.greenDeep,
          elevation: 6,
          insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0x33FFFFFF)),
          ),
          contentTextStyle: TextStyle(
            fontFamily: GoogleFonts.nunito().fontFamily,
            color: AppColors.onNight,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            height: 1.35,
          ),
          actionTextColor: AppColors.flagYellow,
          closeIconColor: AppColors.onNight,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: const Color(0xFFD8F6D8),
          labelTextStyle: WidgetStateProperty.all(
            const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      // Al minimizar o redimensionar la ventana del navegador hay instantes
      // en que mide casi 0 px y ninguna pantalla cabe (el móvil más
      // estrecho tiene unos 280 px). La app se coloca siempre como mínimo
      // en 240 × 140 y lo que sobra se recorta: sin desbordes y sin perder
      // la pantalla abierta.
      builder: (context, child) {
        final size = MediaQuery.sizeOf(context);
        final safe = Size(
          size.width < 240 ? 240 : size.width,
          size.height < 140 ? 140 : size.height,
        );
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: safe.width,
            maxWidth: safe.width,
            minHeight: safe.height,
            maxHeight: safe.height,
            child: MediaQuery(
              // La letra crece con el ajuste del sistema, pero solo hasta
              // 1.3: con más, las cabeceras y listas del móvil no caben.
              data: MediaQuery.of(context).copyWith(
                size: safe,
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.3),
              ),
              // En pantallas anchas el aviso no ocupa todo el ancho: se
              // queda centrado con un ancho de tarjeta.
              child: safe.width >= 700
                  ? Builder(
                      builder: (context) {
                        final theme = Theme.of(context);
                        final snack = theme.snackBarTheme;
                        return Theme(
                          data: theme.copyWith(
                            snackBarTheme: SnackBarThemeData(
                              behavior: snack.behavior,
                              backgroundColor: snack.backgroundColor,
                              elevation: snack.elevation,
                              shape: snack.shape,
                              contentTextStyle: snack.contentTextStyle,
                              actionTextColor: snack.actionTextColor,
                              closeIconColor: snack.closeIconColor,
                              width: 560,
                            ),
                          ),
                          child: child!,
                        );
                      },
                    )
                  : child!,
            ),
          ),
        );
      },
      home: showSplash ? SplashGate(child: home) : home,
    );
  }
}

OutlineInputBorder _fieldBorder(Color color, {double width = 1.2}) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: color, width: width),
    );

class _SessionGate extends StatelessWidget {
  const _SessionGate();

  @override
  Widget build(BuildContext context) {
    final auth = Supabase.instance.client.auth;
    return StreamBuilder<AuthState>(
      stream: auth.onAuthStateChange,
      builder: (context, snapshot) {
        final state = snapshot.data;
        if (state?.event == AuthChangeEvent.passwordRecovery) {
          return const AuthPage(recoveryMode: true);
        }

        if (auth.currentSession == null) {
          final sessionMessage =
              state?.signOutReason == SignOutReason.sessionExpired ||
                  state?.signOutReason == SignOutReason.sessionMissing
              ? 'Tu sesión ha caducado. Inicia sesión de nuevo.'
              : snapshot.hasError
              ? authLinkErrorMessage(snapshot.error)
              : null;
          return AuthPage(sessionMessage: sessionMessage);
        }

        // Invitada desde el panel de administración: primero elige su
        // contraseña.
        if (auth.currentUser?.userMetadata?['needs_password'] == true) {
          return const AuthPage(recoveryMode: true, inviteMode: true);
        }

        // La superadministración entra directamente en su panel; el resto
        // de cuentas, en sus ediciones. La clave por usuario hace que, al
        // cambiar de cuenta, se vuelva a comprobar.
        return _HomeGate(key: ValueKey(auth.currentUser?.id));
      },
    );
  }
}

/// Decide la pantalla principal según el tipo de cuenta.
class _HomeGate extends StatefulWidget {
  const _HomeGate({super.key});

  @override
  State<_HomeGate> createState() => _HomeGateState();
}

class _HomeGateState extends State<_HomeGate> {
  late final Future<bool> _isSuperadmin = AdminRepository(
    Supabase.instance.client,
  ).isSuperadmin().catchError((_) => false);

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _isSuperadmin,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(
          backgroundColor: AppColors.nightMid,
          body: Center(
            child: CircularProgressIndicator(color: AppColors.onNight),
          ),
        );
      }
      return snapshot.data == true ? const AdminPage() : const EditionsPage();
    },
  );
}
