import '../../daily_habits/daily_habits_repository.dart';
import '../../vitals/vitals_repository.dart';
import '../../workouts_sleep/sleep_workout_models.dart';
import '../../workouts_sleep/sleep_workout_repository.dart';
import '../models/agent_models.dart';

/// 将用户确认后的 AI 草稿卡安全分发到既有业务仓储。
class AgentDraftExecutor {
  AgentDraftExecutor({
    required this.dailyHabitsRepo,
    required this.sleepWorkoutRepo,
    required this.vitalsRepo,
  });

  final DailyHabitsRepository dailyHabitsRepo;
  final SleepWorkoutRepository sleepWorkoutRepo;
  final VitalsRepository vitalsRepo;

  Future<void> execute({
    required String profileId,
    required String manualSourceId,
    required AgentDraftAction action,
  }) async {
    final now = DateTime.now();
    switch (action) {
      case MealDraftAction():
        await dailyHabitsRepo.recordMeal(
          profileId: profileId,
          mealType: MealType.fromCode(action.mealType),
          summary: action.summary,
          caloriesKcal: action.caloriesKcal,
          proteinG: action.proteinG,
          carbsG: action.carbsG,
          fatG: action.fatG,
          photoBlobId: action.photoBlobId,
          note: action.note.isEmpty ? 'AI 估算' : action.note,
          recordedAt: action.time?.instant ?? now,
          tzOffsetMinutes: action.time?.offset,
          timePrecision: action.time?.precision ?? 'exact',
        );
      case WaterDraftAction():
        await dailyHabitsRepo.recordWater(
          profileId: profileId,
          amountMl: action.amountMl,
          drinkType: DrinkType.fromCode(action.drinkType),
          note: action.note.isEmpty ? 'AI 助手记录' : action.note,
          recordedAt: now,
        );
      case WorkoutDraftAction():
        if (action.error != null) throw ArgumentError(action.error);
        final durationSec = action.durationMinutes * 60;
        await sleepWorkoutRepo.recordWorkout(
          profileId: profileId,
          sourceId: manualSourceId,
          activityType: WorkoutActivityType.fromCode(action.activityType),
          startAt: now.subtract(Duration(seconds: durationSec)).toUtc(),
          tzOffsetMinutes: now.timeZoneOffset.inMinutes,
          durationSeconds: durationSec,
          distanceMeters: action.distanceMeters,
          avgHr: action.avgHr,
          maxHr: action.maxHr,
          caloriesKcal: action.caloriesKcal,
          note: action.note.isEmpty ? 'AI 助手记录' : action.note,
        );
      case VitalDraftAction():
        if (action.metricType == 'blood_pressure' && action.secondaryValue != null) {
          await vitalsRepo.recordBloodPressure(
            profileId: profileId,
            sourceId: manualSourceId,
            systolic: action.value,
            diastolic: action.secondaryValue!,
            recordedAt: now,
            tzOffsetMinutes: now.timeZoneOffset.inMinutes,
            note: action.note.isEmpty ? 'AI 助手记录' : action.note,
          );
        } else {
          await vitalsRepo.recordVital(
            profileId: profileId,
            sourceId: manualSourceId,
            metricType: action.metricType,
            value: action.value,
            unit: action.unit.isEmpty ? _defaultUnit(action.metricType) : action.unit,
            recordedAt: now,
            tzOffsetMinutes: now.timeZoneOffset.inMinutes,
            note: action.note.isEmpty ? 'AI 助手记录' : action.note,
          );
        }
    }
  }

  String _defaultUnit(String metric) => switch (metric) {
    'weight' => 'kg',
    'height' => 'cm',
    'resting_hr' => 'bpm',
    'spo2' => '%',
    'temperature' => '°C',
    'blood_glucose' => 'mmol/L',
    _ => '',
  };
}
