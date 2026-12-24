import 'package:flutter_test/flutter_test.dart';
import 'package:wake_alarm_sync/services/alarm_arming.dart';

void main() {
  test('the Clock app is asked to replace the alarm it already has', () {
    final intent = AlarmArming.clockAppIntent(7, 19);
    expect(intent.action, 'android.intent.action.SET_ALARM');
    expect(intent.arguments, <String, Object>{
      'android.intent.extra.alarm.HOUR': 7,
      'android.intent.extra.alarm.MINUTES': 19,
      'android.intent.extra.alarm.SKIP_UI': true,
      'android.intent.extra.alarm.MESSAGE': 'Wake Alarm',
      // Every app start asks again; without this each one added an alarm.
      'com.kuhy.clock.extra.REPLACE': true,
    });
  });
}
