import 'dart:async';

import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/widgets/eco_grouped_section.dart';
import 'package:ecotrack_mobile/features/auth_fz152/domain/auth_models.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/auth_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final class const Fz152PolicySheet({super.key}) extends StatelessWidget {
  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: EcoColors.surfacePrimary,
    shape: const RoundedRectangleBorder(
      borderRadius: .vertical(top: .circular(24)),
    ),
    builder: (_) => const Fz152PolicySheet(),
  );

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.5,
      maxChildSize: 0.92,
      builder: (context, controller) => SafeArea(
        child: ListView(
          controller: controller,
          padding: const .fromLTRB(20, 16, 20, 24),
          children: [
            Row(
              children: [
                Icon(
                  PhosphorIconsRegular.shieldCheck,
                  size: 24,
                  color: stage.primary,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Политика конфиденциальности (152-ФЗ)',
                    style: EcoTypography.sectionTitle,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Версия политики: 1.0.0-2026',
              style: EcoTypography.caption,
            ),
            const SizedBox(height: 14),
            const Text(
              '1. Оператор персональных данных (EcoTrack) обеспечивает хранение и первичную обработку персональных данных пользователей-граждан РФ на серверах, расположенных на территории Российской Федерации (ч. 5 ст. 18 152-ФЗ).\n\n'
              '2. Перечень обрабатываемых данных: идентификатор аккаунта OAuth 2.1, отображаемое имя, электронная почта (при передаче провайдером), суточное количество шагов из системных датчиков (без ручного ввода), интервальные GPS-координаты (только при включённом пользователем тумблере) и выбранные участки замещённого транспорта.\n\n'
              '3. Все события выдачи и отзыва согласия фиксируются в неизменяемом журнале согласий 152-ФЗ.\n\n'
              '4. Вы можете в любой момент отозвать согласие или полностью удалить аккаунт с безвозвратным затиранием локальной SQLite БД и защищённого хранилища (ст. 21 152-ФЗ).',
              style: EcoTypography.body,
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Закрыть'),
            ),
          ],
        ),
      ),
    );
  }
}

final class const Fz152ConsentResolutionScreen({super.key})
    extends StatefulWidget {
  @override
  State<Fz152ConsentResolutionScreen> createState() =>
      _Fz152ConsentResolutionScreenState();
}

final class _Fz152ConsentResolutionScreenState()
    extends State<Fz152ConsentResolutionScreen> {
  bool _personalDataAccepted = false;
  bool _healthStepsAccepted = true;
  bool _gpsAccepted = false;

  void _grantConsent() {
    context.read<AuthBloc>().add(
      AuthConsentSubmitted(
        'granted',
        ConsentScopeObject(
          personalData152fz: _personalDataAccepted,
          healthStepsSensor: _healthStepsAccepted,
          backgroundGeolocation: _gpsAccepted,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return PopScope(
      canPop: false,
      child: BlocConsumer<AuthBloc, AuthState>(
        listener: (context, state) {
          if (state case AuthConsentResolutionRequired(:final inlineError?)
              when inlineError.clientAction != .showInline) {
            EcoErrorBannerPresenter.show(context, inlineError);
          } else if (state case AuthError(:final error)) {
            EcoErrorBannerPresenter.show(context, error);
          }
        },
        builder: (context, state) {
          final isSubmitting =
              state is AuthConsentResolutionRequired && state.isSubmitting;
          final AppError? inlineErr = state is AuthConsentResolutionRequired
              ? state.inlineError
              : null;
          return Scaffold(
            backgroundColor: EcoColors.canvas,
            body: SafeArea(
              child: ListView(
                padding: const .fromLTRB(16, 24, 16, 24),
                children: [
                  Align(
                    alignment: .centerLeft,
                    child: Icon(
                      PhosphorIconsRegular.shieldWarning,
                      size: 36,
                      color: stage.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Требуется согласие на обработку ПДн (152-ФЗ)',
                    style: EcoTypography.headline,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Обработка шагов, расчёт CO₂ и синхронизация профиля приостановлены до подтверждения согласия версии 1.0.0-2026.',
                    style: EcoTypography.body,
                  ),
                  const SizedBox(height: 20),
                  EcoGroupedSection(
                    children: [
                      _ConsentToggleTile(
                        title: 'Обязательное согласие на обработку ПДн согласно 152-ФЗ РФ',
                        value: _personalDataAccepted,
                        onChanged: (val) =>
                            setState(() => _personalDataAccepted = val),
                      ),
                      _ConsentToggleTile(
                        title: 'Синхронизация шагов через Health Connect / шагомер',
                        value: _healthStepsAccepted,
                        onChanged: (val) =>
                            setState(() => _healthStepsAccepted = val),
                      ),
                      _ConsentToggleTile(
                        title:
                            'Интервальная запись GPS-маршрутов (опционально)',
                        value: _gpsAccepted,
                        onChanged: (val) => setState(() => _gpsAccepted = val),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: .centerLeft,
                    child: TextButton(
                      onPressed: () =>
                          unawaited(Fz152PolicySheet.show(context)),
                      child: const Text('Читать полный текст согласия 152-ФЗ'),
                    ),
                  ),
                  if (inlineErr != null) ...[
                    const SizedBox(height: 8),
                    EcoInlineErrorCallout(error: inlineErr),
                  ],
                  const SizedBox(height: 18),
                  ElevatedButton(
                    onPressed: _personalDataAccepted && !isSubmitting
                        ? _grantConsent
                        : null,
                    child: isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: EcoColors.surfacePrimary,
                            ),
                          )
                        : const Text('Подтвердить согласие и продолжить'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: isSubmitting
                        ? null
                        : () => context.read<AuthBloc>().add(
                            const AuthLogoutRequested(),
                          ),
                    child: const Text('Выйти из аккаунта'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

final class const _ConsentToggleTile({
  required final String title,
  required final bool value,
  required final ValueChanged<bool> onChanged,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => onChanged(!value),
    child: Padding(
      padding: const .symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: Checkbox(
              value: value,
              onChanged: (v) => onChanged(v ?? false),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(child: Text(title, style: EcoTypography.body)),
        ],
      ),
    ),
  );
}

final class const GoogleFormalPhoneModalScreen({super.key})
    extends StatefulWidget {
  @override
  State<GoogleFormalPhoneModalScreen> createState() =>
      _GoogleFormalPhoneModalScreenState();
}

final class _GoogleFormalPhoneModalScreenState()
    extends State<GoogleFormalPhoneModalScreen> {
  final TextEditingController _phoneController = TextEditingController(
    text: '+7',
  );
  String? _localValidationError;

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  String _normalizeToE164(String raw) {
    final trimmed = raw.trim();
    final digits = trimmed.replaceAll(RegExp('[^0-9]'), '');
    if (digits.length == 11 && digits.startsWith('8')) {
      return '+7${digits.substring(1)}';
    }
    if (trimmed.startsWith('+')) {
      return '+$digits';
    }
    if (digits.length == 10) {
      return '+7$digits';
    }
    return '+$digits';
  }

  void _onPhoneChanged(String raw) {
    final digits = raw.replaceAll(RegExp('[^0-9]'), '');
    if (digits.isEmpty) {
      return;
    }
    if (_localValidationError != null) {
      setState(() => _localValidationError = null);
    }
  }

  void _submit() {
    final e164 = _normalizeToE164(_phoneController.text);
    final isValidE164 = RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(e164);
    final isCompleteRu = !e164.startsWith('+7') || e164.length == 12;
    if (!isValidE164 || !isCompleteRu) {
      setState(
        () => _localValidationError =
            'Введите номер в формате +7 (999) 123-45-67',
      );
      return;
    }
    context.read<AuthBloc>().add(AuthGooglePhoneSubmitted(e164));
  }

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return PopScope(
      canPop: false,
      child: BlocConsumer<AuthBloc, AuthState>(
        listener: (context, state) {
          if (state case AuthError(:final error)) {
            EcoErrorBannerPresenter.show(context, error);
          }
        },
        builder: (context, state) {
          final isSubmitting =
              state is AuthGooglePhoneRequired && state.isSubmitting;
          final String? serverErrorText = state is AuthGooglePhoneRequired
              ? state.inlineError?.uiMessageRu
              : null;
          final displayError = _localValidationError ?? serverErrorText;

          return Scaffold(
            backgroundColor: EcoColors.canvas,
            body: SafeArea(
              child: ListView(
                padding: const .fromLTRB(16, 24, 16, 24),
                children: [
                  Align(
                    alignment: .centerLeft,
                    child: Icon(
                      PhosphorIconsRegular.phone,
                      size: 36,
                      color: stage.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Укажите контактный телефон',
                    style: EcoTypography.headline,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Для завершения авторизации через Google укажите контактный номер телефона.',
                    style: EcoTypography.body.copyWith(
                      color: EcoColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  DecoratedBox(
                    decoration: const BoxDecoration(
                      color: EcoColors.surfacePrimary,
                      borderRadius: .all(.circular(16)),
                    ),
                    child: Padding(
                      padding: const .all(16),
                      child: TextField(
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        inputFormatters: const [_RuPhoneMaskFormatter()],
                        onChanged: _onPhoneChanged,
                        decoration: InputDecoration(
                          labelText: 'Контактный телефон',
                          hintText: '+7 (___) ___-__-__',
                          prefixIcon: const Icon(PhosphorIconsRegular.phone),
                          errorText: displayError,
                          errorMaxLines: 2,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: isSubmitting ? null : _submit,
                    child: isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: EcoColors.surfacePrimary,
                            ),
                          )
                        : const Text('Сохранить и продолжить'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: isSubmitting
                        ? null
                        : () => context.read<AuthBloc>().add(
                            const AuthLogoutRequested(),
                          ),
                    child: const Text('Выйти и выбрать другой вход'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

final class const _RuPhoneMaskFormatter() extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final national = _extractNationalDigits(oldValue.text, newValue.text);
    final formatted = _formatNationalDigits(national);
    final digitsBefore = _countNationalDigitsBefore(
      oldValue.text,
      newValue.text,
      newValue.selection.extentOffset,
    );
    final cursorOffset = _cursorOffsetForDigits(formatted, digitsBefore);
    return TextEditingValue(
      text: formatted,
      selection: .collapsed(offset: cursorOffset),
    );
  }

  static String _extractNationalDigits(String oldText, String newText) {
    var digits = newText.replaceAll(RegExp('[^0-9]'), '');
    if (digits.isEmpty) {
      return '';
    }
    if (digits.length == 11 &&
        (digits.startsWith('7') || digits.startsWith('8'))) {
      digits = digits.substring(1);
    } else if (oldText.startsWith('+7') && digits.startsWith('7')) {
      digits = digits.substring(1);
    } else if (digits.startsWith('8') && digits.length > 1) {
      digits = digits.substring(1);
    }
    return digits.length > 10 ? digits.substring(0, 10) : digits;
  }

  static String _formatNationalDigits(String national) {
    if (national.isEmpty) {
      return '+7';
    }
    if (national.length <= 3) {
      return '+7 ($national';
    }
    if (national.length <= 6) {
      return '+7 (${national.substring(0, 3)}) ${national.substring(3)}';
    }
    if (national.length <= 8) {
      return '+7 (${national.substring(0, 3)}) '
          '${national.substring(3, 6)}-${national.substring(6)}';
    }
    return '+7 (${national.substring(0, 3)}) '
        '${national.substring(3, 6)}-${national.substring(6, 8)}-${national.substring(8)}';
  }

  static int _countNationalDigitsBefore(
    String oldText,
    String newText,
    int extentOffset,
  ) {
    final safeEnd = extentOffset.clamp(0, newText.length);
    var prefixDigits = newText
        .substring(0, safeEnd)
        .replaceAll(RegExp('[^0-9]'), '');
    if ((oldText.startsWith('+7') || newText.startsWith('+7')) &&
        prefixDigits.startsWith('7')) {
      prefixDigits = prefixDigits.substring(1);
    }
    return prefixDigits.length.clamp(0, 10);
  }

  static int _cursorOffsetForDigits(String formatted, int targetDigits) {
    if (targetDigits <= 0) {
      return formatted.length >= 2 ? 2 : formatted.length;
    }
    var seen = 0;
    for (var i = 2; i < formatted.length; i++) {
      final code = formatted.codeUnitAt(i);
      if (code >= 48 && code <= 57) {
        seen++;
        if (seen >= targetDigits) {
          return i + 1;
        }
      }
    }
    return formatted.length;
  }
}
