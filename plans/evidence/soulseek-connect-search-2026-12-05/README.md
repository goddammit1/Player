# Поиск после подключения Soulseek

Проверено на Android-эмуляторе `emulator-5554` в `io.github.goddammit1.player.debug`. Старая сборка была установлена 4 декабря, новую собрали через `flutter build apk --debug --no-pub --dart-define-from-file=env.json` на Flutter 3.41.6.

Сценарий в обеих сборках одинаковый. В режиме «Все» отправили запрос `Daft Punk` при отключённом Soulseek, открыли настройки пунктирным чипом, подключились и вернулись в выдачу.

- Старая сборка показала результаты других источников. Чип стал активным, а запрос в Soulseek ушёл только после ручного выбора источника. [Экран после возврата](before.jpg)
- Новая сборка отправила запрос, пока настройки ещё были открыты. После возврата секция Soulseek содержала альбомы и треки под основной выдачей. Запрос ввели один раз. [Секция Soulseek после возврата](after.jpg)

Фрагменты `adb logcat -d -v threadtime`.

```text
12-05 02:42:56.514 I flutter : [Soulseek] search failed: SoulseekException(ClientNotReadyException): Client not initialized; call connectAsync first (retryable: false)
12-05 02:45:29.423 I flutter : [Soulseek] search "Daft Punk": 2000 raw, 557 tracks after dedup+group+limit
12-05 02:47:28.825 I flutter : [Soulseek] search "Daft Punk": 2000 raw, 746 tracks after dedup+group+limit
```

Вторая строка относится к ручному повтору в старой сборке, третья — к автоматическому поиску в новой.
