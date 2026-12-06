import 'dart:async';

import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/utils/eco_formatters.dart';
import 'package:ecotrack_mobile/core/widgets/eco_filter_chip.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/vehicle_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final class const MyVehicleScreen({super.key}) extends StatefulWidget {
  @override
  State<MyVehicleScreen> createState() => _MyVehicleScreenState();
}

final class _MyVehicleScreenState() extends State<MyVehicleScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _consumptionController = TextEditingController();
  bool _syncedControllers = false;
  String? _consumptionTextError;

  @override
  void initState() {
    super.initState();
    final cubit = context.read<VehicleCubit>();
    if (cubit.state is VehicleLoading) {
      unawaited(cubit.load());
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _consumptionController.dispose();
    super.dispose();
  }

  void _syncControllersIfNeeded(VehicleState state) {
    if (_syncedControllers) return;
    final (String name, double cons) = switch (state) {
      VehicleConfigured(:final draftName, :final draftConsumption) => (
        draftName,
        draftConsumption,
      ),
      VehicleUnconfigured(:final draftName, :final draftConsumption) => (
        draftName,
        draftConsumption,
      ),
      VehicleLoading() => ('', 0.0),
    };
    if (name.isNotEmpty) {
      _nameController.text = name;
      _consumptionController.text = EcoFormatters.formatDecimal(cons);
      _syncedControllers = true;
    }
  }

  double _parseConsumption(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.')) ?? -1.0;

  bool _isValidConsumption(double value) => value >= 0.1 && value <= 50.0;

  void _onConsumptionChanged(String raw, FuelType draftFuel) {
    final parsed = _parseConsumption(raw);
    final isValid = _isValidConsumption(parsed);
    final nextError = isValid ? null : 'Введите число от 0,1 до 50,0';
    if (_consumptionTextError != nextError) {
      setState(() => _consumptionTextError = nextError);
    }
    if (isValid) {
      context.read<VehicleCubit>().selectDraft(
        draftFuel,
        parsed,
        _nameController.text,
      );
    }
  }

  void _onSliderConsumptionChanged(double value, FuelType draftFuel) {
    if (_consumptionTextError != null) {
      setState(() => _consumptionTextError = null);
    }
    context.read<VehicleCubit>().selectDraft(
      draftFuel,
      value,
      _nameController.text,
    );
  }

  void _onSavePressed(FuelType draftFuel) {
    final parsed = _parseConsumption(_consumptionController.text);
    final isValid = _isValidConsumption(parsed);
    if (!isValid) {
      if (_consumptionTextError == null) {
        setState(() => _consumptionTextError = 'Введите число от 0,1 до 50,0');
      }
      return;
    }
    unawaited(
      context.read<VehicleCubit>().saveVehicle(
        _nameController.text,
        draftFuel,
        parsed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return BlocConsumer<VehicleCubit, VehicleState>(
      listener: (context, state) {
        if (state case final VehicleUnconfigured unconfigured
            when unconfigured.feedbackMessage != null) {
          _syncedControllers = false;
          _nameController.text = unconfigured.draftName;
          _consumptionController.text = EcoFormatters.formatDecimal(
            unconfigured.draftConsumption,
          );
          if (_consumptionTextError != null) {
            setState(() => _consumptionTextError = null);
          }
        }
        final err = switch (state) {
          VehicleConfigured(:final activeError) => activeError,
          VehicleUnconfigured(:final activeError) => activeError,
          VehicleLoading() => null,
        };
        final feedback = switch (state) {
          VehicleConfigured(:final feedbackMessage) => feedbackMessage,
          VehicleUnconfigured(:final feedbackMessage) => feedbackMessage,
          VehicleLoading() => null,
        };
        if (err != null) {
          EcoErrorBannerPresenter.show(context, err);
        } else if (feedback != null) {
          EcoTopBannerOverlay.instance.showMessage(feedback);
        }
      },
      builder: (context, state) {
        _syncControllersIfNeeded(state);
        return Scaffold(
          backgroundColor: EcoColors.canvas,
          appBar: AppBar(title: const Text('Мой автомобиль')),
          body: switch (state) {
            VehicleLoading() => Center(
              child: CircularProgressIndicator(color: stage.primary),
            ),
            VehicleConfigured() => _VehicleFormBody(
              isConfigured: true,
              draftFuel: state.draftFuel,
              draftConsumption: state.draftConsumption,
              previewGPerKm: state.previewCo2GPerKm,
              isSaving: state.isSaving,
              nameController: _nameController,
              consumptionController: _consumptionController,
              consumptionError: _consumptionTextError,
              onConsumptionChanged: (raw) =>
                  _onConsumptionChanged(raw, state.draftFuel),
              onSliderConsumptionChanged: (v) =>
                  _onSliderConsumptionChanged(v, state.draftFuel),
              onSavePressed: () => _onSavePressed(state.draftFuel),
            ),
            VehicleUnconfigured() => _VehicleFormBody(
              isConfigured: false,
              draftFuel: state.draftFuel,
              draftConsumption: state.draftConsumption,
              previewGPerKm: state.previewCo2GPerKm,
              isSaving: state.isSaving,
              nameController: _nameController,
              consumptionController: _consumptionController,
              consumptionError: _consumptionTextError,
              onConsumptionChanged: (raw) =>
                  _onConsumptionChanged(raw, state.draftFuel),
              onSliderConsumptionChanged: (v) =>
                  _onSliderConsumptionChanged(v, state.draftFuel),
              onSavePressed: () => _onSavePressed(state.draftFuel),
            ),
          },
        );
      },
    );
  }
}

final class const _VehicleFormBody({
  required final bool isConfigured,
  required final FuelType draftFuel,
  required final double draftConsumption,
  required final double previewGPerKm,
  required final bool isSaving,
  required final TextEditingController nameController,
  required final TextEditingController consumptionController,
  required final String? consumptionError,
  required final ValueChanged<String> onConsumptionChanged,
  required final ValueChanged<double> onSliderConsumptionChanged,
  required final VoidCallback onSavePressed,
}) extends StatelessWidget {
  static String _shortFuelLabel(FuelType fuel) => switch (fuel) {
    .petrol92 => 'АИ-92',
    .petrol95 => 'АИ-95',
    .petrol98 => 'АИ-98',
    .diesel => 'Дизель',
    .lpg => 'Пропан',
    .cng => 'Метан',
    .hybrid => 'Гибрид',
    .electric => 'Электро',
  };

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<VehicleCubit>();
    final stage = EcoStageTheme.stageOf(context);
    final unit = switch (draftFuel) {
      .electric => 'кВт·ч / 100 км',
      .cng => 'м³ / 100 км',
      _ => 'л / 100 км',
    };

    final sliderTheme = SliderTheme.of(context).copyWith(
      trackHeight: 6,
      activeTrackColor: stage.primary,
      inactiveTrackColor: EcoColors.surfaceMuted,
      thumbColor: EcoColors.surfacePrimary,
      overlayColor: stage.softTint,
      trackShape: const RoundedRectSliderTrackShape(),
      tickMarkShape: SliderTickMarkShape.noTickMark,
      thumbShape: _VehicleSliderThumbShape(borderColor: stage.primary),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
    );

    return ListView(
      padding: const .fromLTRB(16, 12, 16, 24),
      children: [
        DecoratedBox(
          decoration: const BoxDecoration(
            color: EcoColors.surfacePrimary,
            borderRadius: .all(.circular(16)),
            border: .fromBorderSide(
              BorderSide(color: EcoColors.borderHairline),
            ),
          ),
          child: Padding(
            padding: const .all(16),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                TextField(
                  controller: nameController,
                  onChanged: (val) =>
                      cubit.selectDraft(draftFuel, draftConsumption, val),
                  decoration: const InputDecoration(
                    labelText: 'Название авто',
                    prefixIcon: Icon(
                      PhosphorIconsRegular.car,
                      size: 24,
                      color: EcoColors.inkSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text('Тип топлива', style: EcoTypography.sectionTitle),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final fuel in FuelType.values)
                      EcoFilterChip(
                        label: _shortFuelLabel(fuel),
                        selected: fuel == draftFuel,
                        onTap: () => cubit.selectDraft(
                          fuel,
                          draftConsumption,
                          nameController.text,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                Text('Средний расход ($unit)', style: EcoTypography.bodyStrong),
                const SizedBox(height: 6),
                SliderTheme(
                  data: sliderTheme,
                  child: Slider(
                    value: draftConsumption.clamp(0.1, 50.0),
                    min: 0.1,
                    max: 50.0,
                    divisions: 499,
                    semanticFormatterCallback: (val) =>
                        '${EcoFormatters.formatDecimal(val)} $unit',
                    onChanged: (v) {
                      consumptionController.text = EcoFormatters.formatDecimal(
                        v,
                      );
                      onSliderConsumptionChanged(v);
                    },
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: consumptionController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: onConsumptionChanged,
                  decoration: InputDecoration(
                    hintText: 'Например, 8,5',
                    prefixIcon: const Icon(PhosphorIconsRegular.gauge),
                    suffixText: unit,
                    errorText: consumptionError,
                    errorMaxLines: 2,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: BoxDecoration(
            color: stage.softTint,
            borderRadius: const .all(.circular(16)),
          ),
          child: Padding(
            padding: const .all(16),
            child: Row(
              children: [
                Icon(
                  PhosphorIconsRegular.plant,
                  size: 24,
                  color: stage.primary,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(
                        'Расчётный выброс',
                        style: EcoTypography.caption.copyWith(
                          color: stage.primary,
                          fontWeight: .w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${EcoFormatters.formatInt(previewGPerKm.round())}${EcoFormatters.nbsp}г${EcoFormatters.nbsp}CO₂ / км',
                        style: EcoTypography.headline,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        ElevatedButton(
          onPressed: isSaving ? null : onSavePressed,
          child: const Text('Сохранить автомобиль'),
        ),
        if (isConfigured) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: isSaving ? null : () => unawaited(cubit.deleteVehicle()),
            style: OutlinedButton.styleFrom(
              backgroundColor: EcoColors.errorTint,
              foregroundColor: EcoColors.error,
              side: .none,
              shape: const RoundedRectangleBorder(
                borderRadius: .all(.circular(16)),
              ),
            ),
            icon: const Icon(PhosphorIconsRegular.trash, size: 20),
            label: const Text('Удалить авто'),
          ),
        ],
      ],
    );
  }
}

final class const _VehicleSliderThumbShape({required final Color borderColor})
    extends SliderComponentShape {
  static const double _radius = 10;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.fromRadius(_radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final fillPaint = Paint()
      ..color = EcoColors.surfacePrimary
      ..style = .fill;
    final borderPaint = Paint()
      ..color = borderColor
      ..strokeWidth = 2.5
      ..style = .stroke;
    canvas
      ..drawCircle(center, _radius, fillPaint)
      ..drawCircle(center, _radius - 1.25, borderPaint);
  }
}
