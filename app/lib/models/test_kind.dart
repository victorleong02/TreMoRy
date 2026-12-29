import 'device_status.dart';
import 'phase_result.dart';

/// The two guided tests. Everything that differs between them is described here,
/// so the screens, PDF and AI summary share the same code.
enum TestKind {
  posture(
    title: 'Flexion/extension test',
    baseline: 'rest',
    phases: [TestPhase.rest, TestPhase.flex, TestPhase.ext],
    steps: [
      TestStep.gotoRest, TestStep.rest,
      TestStep.gotoFlex, TestStep.holdFlex,
      TestStep.gotoExt, TestStep.holdExt,
    ],
    method: 'rest 30 s, flexion hold 30 s, extension hold 30 s, '
        'each after a 5 s get-ready countdown.',
    note: 'Rest frequency is only meaningful if tremor is present at rest.',
  ),
  cup(
    title: 'Cup test',
    baseline: 'empty hand',
    phases: [TestPhase.empty, TestPhase.cup, TestPhase.mouth],
    steps: [
      TestStep.gotoEmpty, TestStep.holdEmpty,
      TestStep.gotoCup, TestStep.holdCup,
      TestStep.gotoMouth, TestStep.holdMouth,
    ],
    method: 'empty hand 30 s, cup in front 30 s, cup near the mouth 30 s, '
        'each after a 10 s break.',
    note: 'The sensor measures the wrist, not the cup. '
        'Only compare tests done with the same cup and grip.',
  );

  const TestKind({
    required this.title,
    required this.baseline,
    required this.phases,
    required this.steps,
    required this.method,
    required this.note,
  });

  final String title;
  final String baseline;        // the first phase; the other two are compared with it
  final List<TestPhase> phases; // the 3 measured phases, in order
  final List<TestStep> steps;   // the 6 device steps, in order
  final String method;          // for the PDF
  final String note;            // limitation shown with the results

  /// Which test do these results belong to?
  static TestKind of(List<PhaseResult> results) =>
      results.any((r) => cup.phases.contains(r.phase)) ? cup : posture;
}
