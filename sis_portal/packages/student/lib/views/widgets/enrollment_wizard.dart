import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// The parts both enrollment forms are built from: the public application (new students and
/// transferees, no account) and re-enrollment (old students, signed in).
///
/// They used to look like two different schools' forms -- one long page against a step-by-step
/// wizard. Every piece of the frame lives here now, so a change to one is a change to both.

/// The amber used for "waiting" and "changed" across both forms.
const enrollmentAmber = Color(0xFFB45309);

/// A step-by-step form: a white top bar with the title, a close button, "Step 2 of 5" and a
/// progress bar; the current step in the middle; Back and Next (or the send button) at the bottom.
class EnrollmentWizard extends StatelessWidget {
  final String title;
  final List<String> steps;
  final int step;

  final VoidCallback? onCancel;
  final Key cancelKey;
  final VoidCallback onBack;
  final VoidCallback onNext;

  /// Shown instead of Next on the last step.
  final Widget sendButton;

  /// While sending, Back and the close button do nothing.
  final bool sending;

  /// Shown above the buttons when Next finds a mistake. A pop-up message would cover the buttons.
  final String? stepError;

  final GlobalKey<FormState> formKey;
  final Widget child;

  const EnrollmentWizard({
    super.key,
    required this.title,
    required this.steps,
    required this.step,
    required this.onCancel,
    this.cancelKey = const ValueKey('cancel_enrollment_button'),
    required this.onBack,
    required this.onNext,
    required this.sendButton,
    required this.sending,
    required this.stepError,
    required this.formKey,
    required this.child,
  });

  bool get _last => step == steps.length - 1;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      ),
                      IconButton(
                        key: cancelKey,
                        tooltip: 'Cancel',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: sending ? null : onCancel,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('Step ${step + 1} of ${steps.length} · ${steps[step]}',
                      key: const ValueKey('step_title'),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary)),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (step + 1) / steps.length,
                      minHeight: 6,
                      backgroundColor: AppColors.borderSubtle,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey('step_scroll_$step'),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Form(key: formKey, child: child),
                ),
              ),
            ),
          ),
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: SafeArea(
              top: false,
              child: LayoutBuilder(builder: (context, box) {
                // On a phone the main button fills the row (easy to reach with a thumb) and Back is an arrow.
                final narrow = box.maxWidth < 480;
                final Widget main = !_last
                    ? FilledButton.icon(
                        key: const ValueKey('next_button'),
                        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                        label: const Text('Next'),
                        onPressed: onNext,
                      )
                    : sendButton;
                final buttons = Row(
                  children: [
                    if (step > 0)
                      narrow
                          ? IconButton.outlined(
                              key: const ValueKey('back_button'),
                              tooltip: 'Back',
                              icon: const Icon(Icons.arrow_back_rounded),
                              onPressed: sending ? null : onBack,
                            )
                          : OutlinedButton.icon(
                              key: const ValueKey('back_button'),
                              icon: const Icon(Icons.arrow_back_rounded, size: 18),
                              label: const Text('Back'),
                              onPressed: sending ? null : onBack,
                            ),
                    if (narrow) ...[
                      if (step > 0) const SizedBox(width: 10),
                      Expanded(child: main),
                    ] else ...[
                      const Spacer(),
                      main,
                    ],
                  ],
                );
                if (stepError == null) return buttons;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        key: const ValueKey('step_error'),
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 16, color: AppColors.error),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(stepError!,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.error)),
                          ),
                        ],
                      ),
                    ),
                    buttons,
                  ],
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}

/// The plain white card the review step and the parent cards sit in.
final enrollmentCardDecoration = BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(10),
  border: Border.all(color: AppColors.border),
);

/// The blue "Enrollment is open" card, with the button that starts the form.
class EnrollmentOpenBanner extends StatelessWidget {
  final String title;
  final List<String> lines;
  final Widget button;

  const EnrollmentOpenBanner({super.key, required this.title, required this.lines, required this.button});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.primaryLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.primary),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
            const SizedBox(height: 6),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(line, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              ),
            const SizedBox(height: 10),
            button,
          ],
        ),
      );
}

/// A short message card: closed, can't enroll yet, or an error.
class EnrollmentNotice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final List<String> lines;
  final Widget? action;

  const EnrollmentNotice(
      {super.key, required this.icon, required this.color, required this.title, required this.lines, this.action});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  for (final l in lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(l, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    ),
                  if (action != null) ...[const SizedBox(height: 8), action!],
                ],
              ),
            ),
          ],
        ),
      );
}

/// What happens after sending, as a short checklist: done, happening now, or still to come.
class EnrollmentProgressStep extends StatelessWidget {
  final String text;
  final bool done;
  final bool now;

  const EnrollmentProgressStep(this.text, {super.key, required this.done, this.now = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(done ? Icons.check_circle_rounded : (now ? Icons.timelapse_rounded : Icons.radio_button_unchecked),
                size: 18, color: done ? AppColors.success : (now ? enrollmentAmber : AppColors.textMuted)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: TextStyle(fontSize: 13, color: done || now ? AppColors.textPrimary : AppColors.textSecondary)),
            ),
          ],
        ),
      );
}

/// The small rounded label on the "sent" card: "Waiting for the Registrar", "Approved…".
class EnrollmentStatusChip extends StatelessWidget {
  final String text;
  final bool good;

  const EnrollmentStatusChip(this.text, {super.key, required this.good});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: good ? AppColors.accentGreenLight : AppColors.accentAmberLight,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700, color: good ? AppColors.accentGreenDark : enrollmentAmber)),
      );
}

/// A father, mother or guardian, folded to one line until the student opens it: who it is (or
/// "Not given"), their number, and an Add / Edit / Done button.
class EnrollmentContactCard extends StatelessWidget {
  final String relation;
  final Map<String, dynamic> contact;
  final bool open;

  /// Someone has been named in this card.
  final bool given;

  /// Differs from what was on record. Always false on a first application.
  final bool changed;
  final Key toggleKey;
  final VoidCallback onToggle;

  /// The questions, shown when open.
  final Widget fields;

  const EnrollmentContactCard({
    super.key,
    required this.relation,
    required this.contact,
    required this.open,
    required this.given,
    this.changed = false,
    required this.toggleKey,
    required this.onToggle,
    required this.fields,
  });

  static String _t(Object? v) => v == null ? '' : '$v'.trim();

  @override
  Widget build(BuildContext context) {
    final name = [_t(contact['firstName']), _t(contact['middleName']), _t(contact['lastName'])]
        .where((s) => s.isNotEmpty)
        .join(' ');
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: enrollmentCardDecoration.copyWith(
        border: Border.all(color: changed ? const Color(0xFFF59E0B) : AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(relation + (changed ? '  ·  changed' : ''),
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: changed ? enrollmentAmber : AppColors.textSecondary)),
                    const SizedBox(height: 2),
                    Text(
                      given && name.isNotEmpty ? name : (given ? 'No name given yet' : 'Not given'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontStyle: given && name.isNotEmpty ? FontStyle.normal : FontStyle.italic,
                        color: given && name.isNotEmpty ? AppColors.textPrimary : AppColors.textMuted,
                      ),
                    ),
                    if (_t(contact['contactNo']).isNotEmpty)
                      Text(_t(contact['contactNo']), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              TextButton(
                key: toggleKey,
                onPressed: onToggle,
                child: Text(open
                    ? 'Done'
                    : given
                        ? 'Edit'
                        : 'Add'),
              ),
            ],
          ),
          if (open) ...[
            const SizedBox(height: 10),
            Padding(padding: const EdgeInsets.only(right: 6), child: fields),
          ],
        ],
      ),
    );
  }
}
