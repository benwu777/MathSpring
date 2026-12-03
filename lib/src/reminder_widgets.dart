part of '../main.dart';

/// Asks once, after the first practice, whether to turn reminders on.
/// The iOS permission dialog only appears after the user says yes here.
class _ReminderPromptCard extends StatelessWidget {
  const _ReminderPromptCard({required this.reminders});

  final PracticeReminderController reminders;

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings.of(context);
    return _SectionCard(
      cardKey: const ValueKey<String>('reminder_prompt_card'),
      title: strings.reminderPromptTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(strings.reminderPromptBody),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => reminders.answerPrompt(accepted: false),
                  child: Text(strings.reminderPromptDecline),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => reminders.answerPrompt(accepted: true),
                  child: Text(strings.reminderPromptAccept),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shows the prompt card while it is pending; otherwise nothing.
class _ReminderPromptSlot extends StatelessWidget {
  const _ReminderPromptSlot({required this.reminders});

  final PracticeReminderController? reminders;

  @override
  Widget build(BuildContext context) {
    final PracticeReminderController? controller = reminders;
    if (controller == null) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<bool>(
      valueListenable: controller.promptPending,
      builder: (BuildContext context, bool pending, _) => pending
          ? Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _ReminderPromptCard(reminders: controller),
            )
          : const SizedBox.shrink(),
    );
  }
}

class _ReminderSettingsSection extends StatelessWidget {
  const _ReminderSettingsSection({required this.reminders});

  final PracticeReminderController reminders;

  Future<void> _pickTime(BuildContext context, ReminderSettings current) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (picked != null) {
      await reminders.updateSettings(
          current.copyWith(hour: picked.hour, minute: picked.minute));
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings.of(context);
    return ValueListenableBuilder<ReminderSettings>(
      valueListenable: reminders.settings,
      builder: (BuildContext context, ReminderSettings current, _) =>
          _SectionCard(
        title: strings.reminderPromptTitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              key: const ValueKey<String>('reminder_win_back_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(strings.reminderWinBackSwitch),
              value: current.winBackEnabled,
              onChanged: (bool value) => reminders
                  .updateSettings(current.copyWith(winBackEnabled: value)),
            ),
            SwitchListTile(
              key: const ValueKey<String>('reminder_daily_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(strings.reminderDailySwitch),
              value: current.dailyEnabled,
              onChanged: (bool value) => reminders
                  .updateSettings(current.copyWith(dailyEnabled: value)),
            ),
            if (current.dailyEnabled)
              ListTile(
                key: const ValueKey<String>('reminder_time_tile'),
                contentPadding: EdgeInsets.zero,
                title: Text(strings.reminderTimeLabel),
                trailing: Text(
                  MaterialLocalizations.of(context).formatTimeOfDay(
                      TimeOfDay(hour: current.hour, minute: current.minute)),
                ),
                onTap: () => _pickTime(context, current),
              ),
            ValueListenableBuilder<bool>(
              valueListenable: reminders.permissionDenied,
              builder: (BuildContext context, bool denied, _) => denied
                  ? Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings.reminderPermissionOff,
                            style:
                                const TextStyle(color: AppVisualTokens.danger),
                          ),
                        ),
                        TextButton(
                          onPressed: reminders.openSystemSettings,
                          child: Text(strings.reminderOpenSettings),
                        ),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}
