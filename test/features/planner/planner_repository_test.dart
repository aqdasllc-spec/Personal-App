import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/features/planner/data/planner_repository.dart';
import 'package:auraaq/features/planner/domain/models.dart';

import 'planner_helpers.dart';

void main() {
  late PEnv e;
  setUp(() async => e = await PEnv.create());
  tearDown(() => e.close());

  Future<PlannerTask> get(String id) async => (await e.repo.tasks()).firstWhere((t) => t.id == id);
  int written() => e.writes.length;

  group('creating and editing tasks', () {
    test('a minimal task stores only its title (everything else is a default)', () async {
      final id = await e.repo.saveTask(const TaskInput(title: '  Buy milk  '));
      final t = await get(id);
      expect((t.title, t.due, t.planned, t.rrule, t.remindMinutes, t.priority, t.done), ('Buy milk', null, null, '', null, Priority.none, false));
      expect(written(), 1);
    });

    test('every field round-trips', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Report', notes: 'draft + figures', priority: Priority.high, due: d(2026, 11, 20, 17), dueHasTime: true, planned: d(2026, 11, 18, 9), plannedMinutes: 120, rrule: 'FREQ=WEEKLY', remindMinutes: 60));
      final t = await get(id);
      expect((t.notes, t.priority, t.due, t.dueHasTime, t.planned, t.plannedMinutes, t.rrule, t.remindMinutes), ('draft + figures', Priority.high, d(2026, 11, 20, 17), true, d(2026, 11, 18, 9), 120, 'FREQ=WEEKLY', 60));
    });

    test('saving writes ONLY the changed fields', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'A', due: d(2026, 11, 20)));
      final before = written();
      await e.repo.saveTask(TaskInput(title: 'A', due: d(2026, 11, 20), priority: Priority.low), id: id);
      expect(written(), before + 1);
      expect(e.writes.last.$2, 'priority');
      await e.repo.saveTask(TaskInput(title: 'A', due: d(2026, 11, 20), priority: Priority.low), id: id);
      expect(written(), before + 1, reason: 'saving without changes is a no-op');
    });

    test('clearing a field clears it', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'A', due: d(2026, 11, 20, 9), dueHasTime: true, remindMinutes: 10));
      await e.repo.saveTask(const TaskInput(title: 'A'), id: id);
      final t = await get(id);
      expect((t.due, t.dueHasTime, t.remindMinutes), (null, false, null));
    });

    test('validation explains the problem in plain language and stores nothing', () async {
      Future<void> bad(TaskInput t, String part) => expectLater(e.repo.saveTask(t), throwsA(isA<PlannerValidationException>().having((x) => x.message, 'message', contains(part))));
      await bad(const TaskInput(title: '   '), 'title');
      await bad(TaskInput(title: 'x' * 301), 'too long');
      await bad(TaskInput(title: 'x', due: d(2026, 11, 6), rrule: 'FREQ=NOPE'), 'repeat rule');
      await bad(const TaskInput(title: 'x', rrule: 'FREQ=DAILY'), 'date to start');
      await bad(const TaskInput(title: 'x', remindMinutes: 10), 'due date or a planned time');
      await bad(TaskInput(title: 'x', due: d(2026, 11, 6), remindMinutes: -1), 'reminder');
      await bad(TaskInput(title: 'x', planned: d(2026, 11, 6, 9), plannedMinutes: 1), 'time block');
      expect(await e.repo.tasks(), isEmpty);
      expect(written(), 0);
    });

    test('delete is soft and restorable', () async {
      final id = await e.repo.saveTask(const TaskInput(title: 'A'));
      await e.repo.deleteTask(id);
      expect(await e.repo.tasks(), isEmpty);
      await e.repo.restoreTask(id);
      expect((await e.repo.tasks()).single.id, id);
    });
  });

  group('completing tasks', () {
    test('a normal task is closed and can be reopened; the result carries undo values', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'A', due: d(2026, 11, 6)));
      final r = await e.repo.setTaskDone(id, true);
      expect(r.advanced, isFalse);
      expect((await get(id)).done, isTrue);
      await e.repo.setTaskDone(id, false);
      expect((await get(id)).done, isFalse);
    });

    test('a repeating task ADVANCES to its next occurrence instead of closing', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Water plants', due: d(2026, 11, 6), rrule: 'FREQ=DAILY'));
      final r = await e.repo.setTaskDone(id, true, now: d(2026, 11, 6, 10));
      expect(r.advanced, isTrue);
      final t = await get(id);
      expect(t.done, isFalse);
      expect(t.due, d(2026, 11, 7));
    });

    test('completing an OVERDUE repeating task jumps to the next occurrence after today, not the next missed one', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Gym', due: d(2026, 10, 26, 18), dueHasTime: true, rrule: 'FREQ=WEEKLY;BYDAY=MO,TH'));
      await e.repo.setTaskDone(id, true, now: d(2026, 11, 6, 10)); // Friday
      expect((await get(id)).due, d(2026, 11, 9, 18), reason: 'next Monday, keeping 18:00');
    });

    test('the planned time block moves with the due date', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Review', due: d(2026, 11, 6), planned: d(2026, 11, 5, 14), plannedMinutes: 60, rrule: 'FREQ=WEEKLY'));
      await e.repo.setTaskDone(id, true, now: d(2026, 11, 6, 9));
      final t = await get(id);
      expect((t.due, t.planned), (d(2026, 11, 13), d(2026, 11, 12, 14)));
    });

    test('a repeating task anchored only on a planned time advances that', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Stretch', planned: d(2026, 11, 6, 7), plannedMinutes: 10, rrule: 'FREQ=DAILY'));
      await e.repo.setTaskDone(id, true, now: d(2026, 11, 6, 7, 30));
      expect((await get(id)).planned, d(2026, 11, 7, 7));
    });

    test('when the rule has ended the final occurrence is simply closed', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Course', due: d(2026, 11, 6), rrule: 'FREQ=DAILY;COUNT=1'));
      final r = await e.repo.setTaskDone(id, true, now: d(2026, 11, 6, 9));
      expect(r.advanced, isFalse);
      expect((await get(id)).done, isTrue);
    });

    test('undo values restore the previous state after an advance', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Daily', due: d(2026, 11, 6), rrule: 'FREQ=DAILY'));
      final r = await e.repo.setTaskDone(id, true, now: d(2026, 11, 6, 9));
      await e.repo.restoreTaskFields(id, r.before);
      final t = await get(id);
      expect((t.due, t.done), (d(2026, 11, 6), false));
    });
  });

  group('events', () {
    test('create, edit only what changed, delete', () async {
      final id = await e.repo.saveEvent(EventInput(title: 'Dentist', start: d(2026, 11, 10, 14), end: d(2026, 11, 10, 15), remindMinutes: 60));
      var ev = (await e.repo.events()).single;
      expect((ev.title, ev.start, ev.end, ev.allDay, ev.remindMinutes), ('Dentist', d(2026, 11, 10, 14), d(2026, 11, 10, 15), false, 60));
      final before = written();
      await e.repo.saveEvent(EventInput(title: 'Dentist', start: d(2026, 11, 10, 14), end: d(2026, 11, 10, 15, 30), remindMinutes: 60), id: id);
      expect(written(), before + 1);
      ev = (await e.repo.events()).single;
      expect(ev.end, d(2026, 11, 10, 15, 30));
      await e.repo.deleteEvent(id);
      expect(await e.repo.events(), isEmpty);
    });

    test('all-day and repeating events round-trip', () async {
      await e.repo.saveEvent(EventInput(title: 'Holiday', start: d(2026, 12, 24), end: d(2026, 12, 27), allDay: true, rrule: 'FREQ=YEARLY'));
      final ev = (await e.repo.events()).single;
      expect((ev.allDay, ev.rrule, ev.end), (true, 'FREQ=YEARLY', d(2026, 12, 27)));
    });

    test('validation: must end after it starts, sane length, valid rule', () async {
      Future<void> bad(EventInput x, String part) => expectLater(e.repo.saveEvent(x), throwsA(isA<PlannerValidationException>().having((v) => v.message, 'message', contains(part))));
      await bad(EventInput(title: 'x', start: d(2026, 11, 6, 10), end: d(2026, 11, 6, 10)), 'end after');
      await bad(EventInput(title: 'x', start: d(2026, 11, 6), end: d(2026, 11, 6), allDay: true), 'one day');
      await bad(EventInput(title: 'x', start: d(2026, 11, 6), end: d(2028, 1, 1), allDay: true), 'at most a year');
      await bad(EventInput(title: '', start: d(2026, 11, 6, 9), end: d(2026, 11, 6, 10)), 'title');
      await bad(EventInput(title: 'x', start: d(2026, 11, 6, 9), end: d(2026, 11, 6, 10), rrule: 'nonsense'), 'repeat rule');
      expect(await e.repo.events(), isEmpty);
    });
  });

  test('a deleted task is gone and can be restored', () async {
    final id = await e.repo.saveTask(const TaskInput(title: 'Old'));
    await e.repo.deleteTask(id);
    expect(await e.repo.tasks(), isEmpty);
    await e.repo.restoreTask(id);
    expect(await e.repo.tasks(), hasLength(1));
  });

  group('sub-tasks (checklist)', () {
    ChecklistItem item(String id, String title, {bool done = false}) => ChecklistItem(id: id, title: title, done: done);

    test('a task with no sub-tasks writes nothing extra; sub-tasks round-trip with order, ticks and blanks dropped', () async {
      final plain = await e.repo.saveTask(const TaskInput(title: 'Plain'));
      expect((await get(plain)).checklist, isEmpty);
      final fields = e.writes.where((o) => o.$1 == plain).map((o) => o.$2);
      expect(fields, isNot(contains('checklist')), reason: 'the default [] is the column default');

      final id = await e.repo.saveTask(TaskInput(title: 'Trip', checklist: [item('a', 'Passport'), item('b', '   '), item('c', ' Tickets ', done: true)]));
      final t = await get(id);
      expect(t.checklist, [item('a', 'Passport'), item('c', 'Tickets', done: true)]);
    });

    test('ticking one sub-task writes only the checklist field, and is a no-op when already in that state', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Trip', checklist: [item('a', 'Passport'), item('c', 'Tickets')]));
      final before = written();
      await e.repo.setChecklistItemDone(id, 'a', true);
      expect((await get(id)).checklist.map((c) => c.done), [true, false]);
      final fresh = e.writes.skip(before).toList();
      expect(fresh.map((o) => o.$2), ['checklist']);
      await e.repo.setChecklistItemDone(id, 'a', true);
      await e.repo.setChecklistItemDone(id, 'missing', true);
      expect(written(), before + 1);
    });

    test('editing a task changes the checklist field only when the sub-tasks changed', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Trip', checklist: [item('a', 'Passport')]));
      final base = written();
      await e.repo.saveTask(TaskInput(title: 'Trip 2', checklist: [item('a', 'Passport')]), id: id);
      expect(e.writes.skip(base).map((o) => o.$2), ['title']);
      await e.repo.saveTask(TaskInput(title: 'Trip 2', checklist: [item('a', 'Passport'), item('b', 'Visa')]), id: id);
      expect((await get(id)).checklist.length, 2);
    });

    test('limits: at most 100 sub-tasks and 200 characters each', () async {
      await expectLater(e.repo.saveTask(TaskInput(title: 'x', checklist: [for (var i = 0; i < 101; i++) item('$i', 'n$i')])), throwsA(isA<PlannerValidationException>()));
      await expectLater(e.repo.saveTask(TaskInput(title: 'x', checklist: [item('a', 'y' * 201)])), throwsA(isA<PlannerValidationException>()));
    });

    test('completing a REPEATING task starts the next occurrence with every sub-task unticked; undo restores the ticks', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Weekly review', due: d(2026, 11, 9), rrule: 'FREQ=WEEKLY', checklist: [item('a', 'Inbox', done: true), item('b', 'Plan', done: true)]));
      final r = await e.repo.setTaskDone(id, true, now: d(2026, 11, 9, 10));
      expect(r.advanced, isTrue);
      final t = await get(id);
      expect(t.due, d(2026, 11, 16));
      expect(t.checklist.map((c) => c.done).toList(), [false, false]);
      await e.repo.restoreTaskFields(id, r.before);
      final back = await get(id);
      expect(back.due, d(2026, 11, 9));
      expect(back.checklist.map((c) => c.done).toList(), [true, true]);
    });

    test('a one-off task keeps its ticks when completed', () async {
      final id = await e.repo.saveTask(TaskInput(title: 'Once', checklist: [item('a', 'Step', done: true)]));
      await e.repo.setTaskDone(id, true);
      expect((await get(id)).checklist.single.done, isTrue);
    });

    test('decoding is forgiving: garbage or wrong shapes give an empty / partial list, never a crash', () {
      expect(decodeChecklist('nope'), isEmpty);
      expect(decodeChecklist('{"a":1}'), isEmpty);
      expect(decodeChecklist('[{"id":"x","title":"ok","done":true},{"id":1,"title":"bad"},5]'), [item('x', 'ok', done: true)]);
    });
  });
}
