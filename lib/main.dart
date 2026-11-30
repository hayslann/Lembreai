import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'brand_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'reminder_parser.dart';
import 'assistant_service.dart';
import 'alert_preferences.dart';
import 'plan_catalog.dart';
import 'legal_text.dart';
import 'account_screen.dart';
import 'account_service.dart';
import 'test_ad_banner.dart';
import 'rewarded_ad_demo.dart';
import 'app_update_service.dart';

final alarms = FlutterLocalNotificationsPlugin();
bool _alarmServicesInitialized = false;


Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Exibe a interface antes de chamar plugins nativos de notificações/horário.
  // Uma falha nesses plugins não deve impedir a abertura do LembreAI.
  try {
    tzdata.initializeTimeZones();
  } catch (_) {
    // Falha no banco de fusos nao pode impedir a abertura do app.
  }
  runApp(const LembreAI());
}

Future<void> _ensureAlarmServicesInitialized() async {
  if (_alarmServicesInitialized) return;
  try {
    final deviceTimezone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(deviceTimezone.identifier));
  } catch (_) {
    tz.setLocalLocation(tz.getLocation('America/Sao_Paulo'));
  }
  await alarms.initialize(const InitializationSettings(
    android: AndroidInitializationSettings('ic_stat_reminder'),
  ));
  _alarmServicesInitialized = true;
}

class Reminder {
  final int id;
  final String title;
  final DateTime when;
  final String location;
  bool done;
  final DateTime? dailyUntil;
  final bool previousDay;
  final bool dateOnly;
  final int advanceMinutes;
  String get alertLabel {
    if (dailyUntil != null) {
      final end = DateTime(dailyUntil!.year,dailyUntil!.month,dailyUntil!.day-1);
      return 'Todos os dias às ${when.hour.toString().padLeft(2,"0")}:${when.minute.toString().padLeft(2,"0")} até ${end.day}/${end.month}/${end.year}';
    }
    return previousDay ? 'Um aviso na véspera' : advanceMinutes == 0 ? 'No horário' : advanceLabel(advanceMinutes)+' e no horário';
  }

  Reminder(this.id, this.title, this.when, {
    this.done = false,
    this.location = '',
    this.advanceMinutes = 0, this.dailyUntil, this.previousDay = false, this.dateOnly = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'when': when.toIso8601String(),
    'location': location,
    'done': done,
    'advanceMinutes': advanceMinutes, 'dailyUntil':dailyUntil?.toIso8601String(), 'previousDay':previousDay, 'dateOnly':dateOnly,
  };

  factory Reminder.fromJson(Map<String, dynamic> v) =>
      Reminder(v['id'] as int, v['title'] as String,
        DateTime.parse(v['when'] as String),
        done: v['done'] == true,
        location: v['location'] is String ? v['location'] as String : '',
        advanceMinutes: normalizedAdvanceMinutes(v['advanceMinutes']), dailyUntil:DateTime.tryParse(v['dailyUntil'] as String? ?? ''), previousDay:v['previousDay']==true, dateOnly:v['dateOnly']==true);
}

String alarmFailure(Object error) {
  if (error is StateError) return error.message;
  if (error is PlatformException) {
    final detail = (error.message ?? '').split('\n').first;
    return detail.isEmpty ? error.code : '${error.code} — $detail';
  }
  return 'Falha interna (${error.runtimeType}).';
}

const popupAlarm = NotificationDetails(android: AndroidNotificationDetails(
  'lembreai_alarmes', 'LembreAI — alarmes na tela',
  importance: Importance.max, priority: Priority.max,
  category: AndroidNotificationCategory.alarm, fullScreenIntent: true,
  audioAttributesUsage: AudioAttributesUsage.alarm,
));

/// Agenda avisos sonoros usando o canal específico da nova versão.
/// O som depende de permissão, volume, modo silencioso e economia de bateria.
Future<bool> scheduleReminder(Reminder r, {bool requestPermissions = false}) async {
  await _ensureAlarmServicesInitialized();
  final android = alarms.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  if (requestPermissions) {
    final notificationsGranted = await android?.requestNotificationsPermission();
    if (notificationsGranted == false) {
      throw StateError('Permissão de notificações não concedida.');
    }
    // No Android 12+, o usuário precisa autorizar alarmes precisos.
    try {
      await android?.requestExactAlarmsPermission();
    } catch (_) {
      // Alguns Androids não permitem abrir essa tela; agenda com
      // horário aproximado no lugar de abandonar o lembrete.
    }
  }
  final exact = await android?.canScheduleExactNotifications() == true;
  const details = NotificationDetails(
    android: AndroidNotificationDetails(
      'lembreai_lembretes_sonoros_v2', 'LembreAI — avisos sonoros',
      channelDescription: 'Lembretes antes e no horário de cada compromisso',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
      category: AndroidNotificationCategory.reminder,
    ),
  );
  // Limpa os 3 slots usados na versão antiga (incluindo aviso de 1 dia).
  await cancelReminder(r);
  final now = DateTime.now();
  if (r.dailyUntil != null) {
    if (!r.dailyUntil!.isAfter(now)) throw StateError('Esta série já terminou.');
    String day(DateTime d) => d.toIso8601String().split('T').first;
    await const MethodChannel('lembreai/daily').invokeMethod<void>('schedule',{
      'id':r.id,'title':r.title,'first':day(r.when),'until':day(r.dailyUntil!),
      'hour':r.when.hour,'minute':r.when.minute,
    });
    return exact;
  }
  if (r.previousDay && r.when.isAfter(now)) {
    final alert = previousDayAlert(r.when,now);
    final tomorrow = DateTime(now.year,now.month,now.day+1);
    final body = r.when.isBefore(tomorrow) ? 'Seu compromisso é hoje.' : 'Seu compromisso é amanhã.';
    if (!alert.isAfter(now)) {
      await alarms.show(r.id*3, r.title, body, details);
    } else {
      await alarms.zonedSchedule(r.id*3,r.title,body,tz.TZDateTime.from(alert,tz.local),details,
        androidScheduleMode:exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:UILocalNotificationDateInterpretation.absoluteTime);
    }
    return exact;
  }
  final moments = calculateAlertMoments(
      r.when, r.advanceMinutes, DateTime.now());
  if (moments.isEmpty) throw StateError('O horário passou antes de programar o aviso.');
  for (final moment in moments) {
    await alarms.zonedSchedule(
      r.id * 3 + moment.slot, '🔔 ' + r.title,
      moment.body + (r.location.isEmpty ? '' : '\nLocal: ' + r.location),
      tz.TZDateTime.from(moment.when, tz.local),
      moment.slot == 2 ? popupAlarm : details,
      payload: moment.slot == 2 ? 'lembreai_alarm' : null,
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }
  // false significa que o Android pode atrasar o toque.
  return exact;
}

Future<void> cancelReminder(Reminder r) async {
  await _ensureAlarmServicesInitialized();
  if (r.dailyUntil != null) await const MethodChannel('lembreai/daily').invokeMethod<void>('cancel',{'id':r.id});
  for (var i = 0; i < 3; i++) {
    await alarms.cancel(r.id * 3 + i);
  }
}

class LembreAI extends StatelessWidget {
  const LembreAI({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'LembreAI', debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff7844ed), brightness: Brightness.dark),
      scaffoldBackgroundColor: const Color(0xff14121b),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xff1c1827), centerTitle:false),
      inputDecorationTheme: InputDecorationTheme(filled:true, fillColor:const Color(0xff25212f),
        border:OutlineInputBorder(borderRadius:BorderRadius.circular(18))),
      useMaterial3: true,
    ),
    home: const SplashScreen(),
  );
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController animation;
  @override
  void initState() {
    super.initState();
    animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..forward();
    Future.delayed(const Duration(milliseconds: 2100), () {
      if (mounted) Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const MainScreen()));
    });
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfffaf7ff),
    body: SafeArea(
      child: Center(
        child: AnimatedBuilder(
          animation: animation,
          builder: (context, child) => Opacity(
            opacity: Curves.easeOut.transform(animation.value),
            child: Transform.scale(
              scale: 0.91 + 0.09 * Curves.easeOut.transform(animation.value),
              child: child,
            ),
          ),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              BrandLogo(size: 280),
              SizedBox(height: 16),
              Text(
                'Sua IA para lembrar do que importa.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xff431263),
                  fontSize: 17,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(height: 32),
              CircularProgressIndicator(color: Color(0xff7915d6)),
            ],
          ),
        ),
      ),
    ),
  );
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});
  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  late final Future<PackageInfo> appPackageInfo = PackageInfo.fromPlatform();
  final input = TextEditingController();
  final nameInput = TextEditingController();
  final chatScroll = ScrollController();
  bool termsAccepted = false;
  bool termsChecked = false;
  bool consentTestAds = false;
  AppUpdate? availableUpdate;
  bool updateBusy = false;
  double downloadProgress = 0;
  Uint8List? attachedPhoto;
  String? attachedMime;
  String? attachedName;
  final picker = ImagePicker();
  final messages = <(bool, String)>[
    (false, 'Oi! Sou o LembreAI 💜 Organizo sua agenda e seus lembretes. Pode escrever naturalmente, colar um convite ou enviar uma foto com datas e horários.')
  ];
  final reminders = <Reminder>[];
  String name = '';
  bool loaded = false;
  bool sending = false;
  bool listening = false;

  int page = 0;
  Timer? presenceTimer;
  bool appIsVisible=true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
    recordOnlinePresence();
    presenceTimer=Timer.periodic(const Duration(minutes:1),(_){
      if(appIsVisible)recordOnlinePresence();
    });
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    appIsVisible=state==AppLifecycleState.resumed;
    if(appIsVisible)recordOnlinePresence();
  }
  Future<void> recordOnlinePresence() async {
    try {await AccountService.recordActivity();} catch (_) {}
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    presenceTimer?.cancel();
    input.dispose();nameInput.dispose();chatScroll.dispose();super.dispose();
  }
  Future<void> load() async {
    late final SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {
      // Falha na leitura local não deve deixar a tela presa no carregamento.
      if (!mounted) return;
      setState(() => loaded = true);
      return;
    }
    final raw = prefs.getString('reminders');
    try {
      if (raw != null) {
        reminders.addAll((jsonDecode(raw) as List)
            .map((e) => Reminder.fromJson(Map<String, dynamic>.from(e as Map))));
      }
    } catch (_) {}
    // Conversas ficam apenas no aparelho; imagens nunca são persistidas no chat.
    try {
      final stored = prefs.getString('chat_history');
      if (stored != null) {
        final items = jsonDecode(stored) as List;
        final restored = <(bool,String)>[];
        for (final item in items.take(120)) {
          if (item is! Map) continue;
          if (item['text'] is! String || item['mine'] is! bool) continue;
          restored.add((item['mine'] as bool, (item['text'] as String).substring(
            0, (item['text'] as String).length.clamp(0, 2500).toInt())));
        }
        if (restored.isNotEmpty) {
          messages..clear()..addAll(restored);
        }
      }
    } catch (_) { /* Histórico corrompido não impede a abertura. */ }
    if (!mounted) return;
    setState(() {
      name = prefs.getString('name') ?? '';
      nameInput.text = name;
      termsAccepted = prefs.getString('terms_accepted_version') == termsVersion;
      consentTestAds = prefs.getBool('show_test_ads') == true;
      loaded = true;
    });
    scrollToLatest();
    // Alarmes já registrados permanecem sob controle dos receivers Android.
    // Não inicialize plugins nativos em segundo plano durante a abertura.
    checkUpdates(silent: true);
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('reminders', jsonEncode(reminders.map((e)=>e.toJson()).toList()));
  }
  String upcomingSummary() {
    final upcoming = reminders.where((r) => !r.done)
        .toList()..sort((a, b) => a.when.compareTo(b.when));
    if (upcoming.isEmpty) {
      return 'Você não tem lembretes ativos cadastrados neste aparelho.';
    }
    final rows = upcoming.take(10).map((r) =>
        '• ' + r.title + ' — ' + displayDate(r) + ' · ' + r.alertLabel +
        (r.location.isEmpty ? '' : ' — ' + r.location)).join('\n');
    return 'Estes são seus lembretes ativos neste aparelho:\n' + rows;
  }

  bool isListing(String text) {
    final t = text.toLowerCase();
    return t.contains('meus lembretes') ||
        t.contains('minha agenda') ||
        t.contains('meus compromissos') ||
        t.contains('o que tenho marcado') ||
        t.contains('o que tenho agendado') ||
        t.contains('quais lembretes');
  }

  Future<bool> askConfirmation(String title, String detail) async {
    if (!mounted) return false;
    return await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Voltar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirmar')),
        ],
      ),
    ) ?? false;
  }

  void scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !chatScroll.hasClients) return;
      chatScroll.animateTo(
        chatScroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> persistMessages() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final entries = messages.length > 120
          ? messages.sublist(messages.length - 120) : messages;
      await prefs.setString('chat_history', jsonEncode([
        for (final msg in entries)
          {'mine': msg.$1, 'text': msg.$2.length > 2500
              ? msg.$2.substring(0, 2500) : msg.$2}
      ]));
    } catch (_) { /* Salvar chat é opcional; lembretes continuam funcionando. */ }
  }

  void bot(String text) {
    if (mounted) {
      setState(() => messages.add((false, text)));
      scrollToLatest();
      persistMessages();
    }
  }

  Future<void> showDocument(String title, String body) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SizedBox(width: 540, child: SingleChildScrollView(
          child: SelectableText(body))),
        actions: [
          TextButton(onPressed: ()=>Navigator.pop(dialogContext),
            child: const Text('Fechar')),
        ],
      ),
    );
  }

  void showPlans() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16,8,16,18),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text('Planos LembreAI',style:TextStyle(
                fontSize:22,fontWeight:FontWeight.bold)),
              const SizedBox(height:8),
              if (personalBetaUnlimited)
                const ListTile(leading: Icon(Icons.check_circle_outline),
                  title: Text('Beta gratuita — lembretes ilimitados'),
                  subtitle: Text('Sem mensalidade, créditos ou anúncios obrigatórios.'))
              else
                const Text('Você usa o plano gratuito. Os valores abaixo são '
                  'propostas; assinaturas e cobranças ainda não estão ativas.'),
              const SizedBox(height:12),
              if (!personalBetaUnlimited) for (final plan in plans)
                Card(child: ListTile(
                  leading: Icon(plan.available
                    ? Icons.check_circle_outline : Icons.lock_outline),
                  title: Text(plan.name+' — '+plan.monthlyPrice),
                  subtitle: Text(plan.activeLimit.toString()+
                    ' lembretes ativos'+
                    (plan.available?' • disponível':' • em preparação')),
                )),
              if (!personalBetaUnlimited) const RewardedAdDemo(),
              if (!personalBetaUnlimited && consentTestAds) const TestAdBanner(),
              const SizedBox(height:8),
              const Text('Os avisos não são garantidos em situações de '
                'bateria descarregada, falta de permissão ou restrições do Android.'),
              const SizedBox(height:8),
              TextButton(onPressed:()=>Navigator.pop(sheetContext),
                child:const Text('Voltar')),
            ],
          ),
        ),
      ),
    );
  }

  /// Verifica novas versoes sem interromper o cliente.
  Future<void> checkUpdates({bool silent=false}) async {
    if (!mounted || updateBusy) return;
    setState(() => updateBusy=true);
    try {
      final latest=await AppUpdateService.check();
      if (!mounted) return;
      setState(() => availableUpdate=latest);
      if (!silent && latest == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Você já está com a versão mais recente do LembreAI.')));
      }
    } catch (_) {
      if (!mounted || silent) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Não consegui conferir atualizações agora. '
          'Verifique a internet e tente novamente.')));
    } finally {
      if (mounted) setState(() => updateBusy=false);
    }
  }

  Future<void> installAvailableUpdate() async {
    final update=availableUpdate;
    if (update==null || updateBusy) return;
    final approved=await showDialog<bool>(
      context:context,
      builder:(ctx)=>AlertDialog(
        title:Text('Atualizar para LembreAI ${update.version}?'),
        content:const Text('O LembreAI vai baixar a atualização diretamente '
          'do GitHub e verificar a integridade do APK. '
          'Depois, o Android pedirá sua confirmação para instalar. '
          '\\n\\nIMPORTANTE: as versões de teste anteriores podem ter '
          'assinaturas diferentes. Se o Android rejeitar a atualização, '
          'não desinstale sem salvar seus lembretes.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),
            child:const Text('Agora não')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),
            child:const Text('Baixar e atualizar')),
        ],
      ),
    ) ?? false;
    if (!approved || !mounted) return;
    setState(() { updateBusy=true; downloadProgress=0; });
    try {
      await AppUpdateService.downloadAndInstall(update,onProgress:(value){
        if(mounted && (value>=1 || value-downloadProgress>=0.025)) {
          setState(()=>downloadProgress=value);
        }
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          duration: Duration(seconds: 8),
          content: Text('O instalador do Android foi aberto. Confirme em '
            '“Instalar” para concluir. Se aparecer “App não instalado”, '
            'não desinstale antes de salvar seus lembretes.'),
        ));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:Text(e.toString().replaceFirst('Bad state: ',''))));
    } finally {
      if (mounted) setState(() => updateBusy=false);
    }
  }

  Future<void> configureCenterPopup() async {
    const popup = MethodChannel('lembreai/popup');
    try {
      final allowed = await popup.invokeMethod<bool>('allowed') == true;
      if (!mounted) return;
      final settings = await showDialog<bool>(context: context, builder: (ctx) =>
        AlertDialog(title: const Text('Pop-up no centro da tela'),
          content: Text(allowed ? 'O Android permite mostrar lembretes sobre outros apps.'
            : 'Para ver o lembrete enquanto usa outro app, escolha LembreAI e permita exibir sobre outros aplicativos.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Testar aqui')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Abrir configurações')),
          ]));
      if (settings == true) await popup.invokeMethod<void>('settings');
      if (settings == false && mounted) await testNotificationSound();
    } on PlatformException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'Configuração indisponível.')));
    }
  }

  Future<void> checkAlarmPermissions() async {
    String status;
    try {
      final android = alarms.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android == null) throw StateError('Serviço de alarmes indisponível.');
      final notifications = await android.areNotificationsEnabled() == true ||
          await android.requestNotificationsPermission() == true;
      final exact = await android.canScheduleExactNotifications() == true ||
          await android.requestExactAlarmsPermission() == true;
      final popup = await android.requestFullScreenIntentPermission() == true;
      status = 'Tela cheia: ${popup ? "permitida" : "desativada"}. '
          'Notificações: ${notifications ? "permitidas" : "desativadas"}. '
          'Alarmes exatos: ${exact ? "permitidos" : "desativados"}.';
    } catch (error) {
      status = alarmFailure(error);
    }
    if (mounted) await showDialog<void>(context: context, builder: (ctx) =>
      AlertDialog(title: const Text('Permissões dos lembretes'), content: Text(status),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar'))]));
  }

  Future<void> showPreferences() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize:MainAxisSize.min,children:[
          const Text('Privacidade e dados',style:TextStyle(
            fontSize:20,fontWeight:FontWeight.bold)),
          ListTile(leading:const Icon(Icons.picture_in_picture_alt),
            title:const Text('Pop-up no centro da tela'),
            onTap:() { Navigator.pop(sheetContext); configureCenterPopup(); }),
          ListTile(leading:const Icon(Icons.alarm),
            title:const Text('Notificações e alarmes'),
            onTap:() { Navigator.pop(sheetContext); checkAlarmPermissions(); }),
          ListTile(leading:const Icon(Icons.description_outlined),
            title:const Text('Termos de uso'),
            onTap:()=>showDocument('Termos de uso',appTerms)),
          ListTile(leading:const Icon(Icons.privacy_tip_outlined),
            title:const Text('Como seus dados são tratados'),
            onTap:()=>showDocument('Privacidade',privacySummary)),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: consentTestAds,
            title: const Text('Mostrar anúncios de teste'),
            subtitle: const Text('Demonstrações do Google, sem pagamento. '
              'Anúncios reais dependem da aprovação da conta AdMob.'),
            onChanged: (value) async {
              final enabled = value == true;
              setState(() => consentTestAds = enabled);
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool('show_test_ads', enabled);
            },
            controlAffinity: ListTileControlAffinity.leading,
          ),
          FutureBuilder<PackageInfo>(
            future: appPackageInfo,
            builder: (context, snapshot) {
              final info = snapshot.data;
              return ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Versão do aplicativo'),
                subtitle: Text(info == null
                  ? 'Consultando…'
                  : '${info.version} (${info.buildNumber})'),
              );
            },
          ),
          ListTile(leading:const Icon(Icons.delete_outline),
            title:const Text('Apagar histórico de conversa'),
            subtitle:const Text('Apaga apenas mensagens deste aparelho.'),
            onTap:() async {
              final ok=await askConfirmation('Limpar conversa?',
                'O histórico salvo no aparelho será apagado. Os lembretes '
                'cadastrados continuarão na Agenda.');
              if (!ok) return;
              final prefs=await SharedPreferences.getInstance();
              await prefs.remove('chat_history');
              if (mounted) setState(() {
                messages..clear()..add((false,'Oi! Sou o LembreAI 💜'));
              });
              if (sheetContext.mounted) Navigator.pop(sheetContext);
            }),
          const SizedBox(height:8),
        ]),
      )));
  }


  Future<bool> authorizeOnlineAI() async {
    if (!AssistantService.isAvailable) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('online_ai_consent') == true) return true;
    if (!mounted) return false;
    final answer = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Usar inteligência artificial online?'),
        content: const Text(
          'Para compreender mensagens e compromissos, o aplicativo enviará '
          'sua mensagem, fotos anexadas, parte da conversa e os lembretes cadastrados para '
          'o servidor e o provedor de inteligência artificial configurado. '
          'Você pode continuar usando lembretes básicos sem ativar isso.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Agora não')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Aceitar e continuar')),
        ],
      ),
    ) ?? false;
    if (answer) await prefs.setBool('online_ai_consent', true);
    return answer;
  }

  Future<void> deleteReminder(Reminder r) async {
    final ok = await askConfirmation(r.dailyUntil == null ? 'Excluir lembrete?' : 'Excluir série diária?',
      '${r.title}\n${displayDate(r)}' + (r.dailyUntil == null ? '' : '\nTodos os avisos futuros desta série serão cancelados.'));
    if (!ok || !mounted || !reminders.contains(r)) return;
    try {
      await cancelReminder(r);
      if (!mounted) return;
      setState(() => reminders.remove(r));
      await save();
      if (mounted) bot('Lembrete excluído: ${r.title}.');
    } catch (_) {
      if (mounted) bot('Não consegui concluir a exclusão. Confira a Agenda e tente novamente.');
    }
  }

  Future<bool> deleteByCommand(String message) async {
    final command = RegExp(r'^(?:por favor[, ]+)?(?:excluir|exclua|exclui|apagar|apague|apaga|cancelar|cancele|cancela|remover|remova)\b\s*(.*)$',caseSensitive:false).firstMatch(message.trim());
    if (command == null) return false;
    final query = command.group(1)!.toLowerCase().replaceFirst(
      RegExp(r'^(?:(?:a|o|meu|minha)\s+)?(?:lembrete|compromisso|agendamento)\b\s*(?:(?:de|da|do)\s+)?'),'')
      .replaceFirst(RegExp(r'^(?:a|o)\s+'),'').replaceAll(RegExp(r'[.!?]+$'),'').trim();
    final exact = reminders.where((r)=>r.title.toLowerCase()==query).toList();
    final matches = exact.isNotEmpty ? exact : reminders.where((r)=>r.title.toLowerCase().contains(query)).toList();
    if(matches.isEmpty){bot('Não encontrei esse lembrete. Você também pode usar a lixeira na Agenda.');return true;}
    Reminder? selected;
    if(matches.length==1){selected=matches.single;} else {
      selected=await showDialog<Reminder>(context:context,builder:(ctx)=>SimpleDialog(
        title:const Text('Qual lembrete deseja excluir?'),children:[
          for(final r in matches) SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,r),
            child:Text('${r.title} · ${displayDate(r)}')),
        ]));
    }
    if(selected!=null && mounted) await deleteReminder(selected);
    return true;
  }

  Future<void> handleExistingReminder(AssistantResponse result) async {
    final id = result.targetId;
    if (id == null) {
      bot('Qual compromisso você deseja alterar? Veja os detalhes na Agenda.');
      return;
    }
    final index = reminders.indexWhere((r) => r.id == id);
    if (index < 0) {
      bot('Não encontrei esse compromisso no seu aparelho.');
      return;
    }
    final original = reminders[index];
    if (result.intent == 'cancel') { await deleteReminder(original); return; }
    if (result.intent == 'complete') {
      final confirmed = await askConfirmation(
        'Concluir lembrete?',
        original.title + '\n' + formatted(original.when),
      );
      if (!confirmed) { bot('Entendido, não alterei o lembrete.'); return; }
      await cancelReminder(original);
      setState(() => original.done = true);
      await save();
      bot('Compromisso marcado como concluído.');
      return;
    }
    if (result.intent == 'update') {
      final suggestion = result.reminder;
      if (suggestion == null) {
        bot('Diga a nova data e o horário desejados.');
        return;
      }
      final confirmed = await askConfirmation(
        'Alterar compromisso?',
        original.title + '\nDe: ' + formatted(original.when) +
        '\nPara: ' + suggestion.title + '\n' + formatted(suggestion.when),
      );
      if (!confirmed) { bot('Tudo bem, mantive o compromisso anterior.'); return; }
      await cancelReminder(original);
      final updated = Reminder(original.id, suggestion.title, suggestion.when,
        location: suggestion.location.isEmpty ? original.location : suggestion.location,
        dailyUntil: original.dailyUntil, previousDay: original.previousDay, dateOnly:original.dateOnly, advanceMinutes: original.advanceMinutes);
      setState(() => reminders[index] = updated);
      await save();
      try {
        final exact = await scheduleReminder(updated, requestPermissions: true);
        bot('Compromisso atualizado para ' + formatted(updated.when) +
          '. Aviso: ' + updated.alertLabel + '.' + (exact ? '' :
            ' O Android pode atrasar os alertas sem permissão de alarme preciso.'));
      } catch (_) {
        bot('Compromisso alterado, mas não consegui programar os avisos. '
            'Confira as permissões de notificação.');
      }
    }
  }


  Future<void> addPhoto(ImageSource source) async {
    if (sending) return;
    try {
      final file=await picker.pickImage(
        source:source,maxWidth:1600,imageQuality:72,requestFullMetadata:false);
      if (file==null) return;
      final bytes=await file.readAsBytes();
      if (bytes.length>3*1024*1024) {
        bot('Essa imagem é grande demais. Tente uma foto menor.');
        return;
      }
      String? mime;
      if (bytes.length>3 && bytes[0]==0xff && bytes[1]==0xd8) {
        mime='image/jpeg';
      } else if (bytes.length>4 && bytes[0]==137 &&
          bytes[1]==80 && bytes[2]==78 && bytes[3]==71) {
        mime='image/png';
      } else if (bytes.length>12 &&
          String.fromCharCodes(bytes.sublist(0,4))=='RIFF' &&
          String.fromCharCodes(bytes.sublist(8,12))=='WEBP') {
        mime='image/webp';
      }
      if (mime==null) {
        bot('Envie uma imagem JPEG, PNG ou WebP.');
        return;
      }
      if (mounted) setState(() {
        attachedPhoto=bytes;attachedMime=mime;attachedName=file.name;
      });
    } catch (_) {
      bot('Não consegui abrir a imagem. Verifique as permissões do celular.');
    }
  }

  Future<void> dictateReminder() async {
    if (listening || sending) return;
    setState(() => listening = true);
    try {
      final spoken = await const MethodChannel('lembreai/voice').invokeMethod<String>('listen');
      if (!mounted || spoken == null || spoken.trim().isEmpty) return;
      final draft = [input.text.trim(), spoken.trim()].where((s) => s.isNotEmpty).join(' ');
      input.value = TextEditingValue(text: draft, selection: TextSelection.collapsed(offset: draft.length));
    } on PlatformException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.message ?? 'O ditado está indisponível.')));
    } finally {
      if (mounted) setState(() => listening = false);
    }
  }

  Future<void> send() async {
    final typed=input.text.trim();
    final photo=attachedPhoto;
    final mime=attachedMime;
    if ((typed.isEmpty && photo==null) || sending) return;
    final message=typed.isEmpty
      ? 'Analise esta imagem e extraia todos os eventos com assunto, data, hora e endereço.'
      : typed;
    input.clear();
    setState(() {
      sending=true;
      messages.add((true,message+(photo==null ? '' : '\n📷 Foto anexada')));
      attachedPhoto=null;attachedMime=null;attachedName=null;
    });
    scrollToLatest();
    persistMessages();
    try {
      if (photo == null && await deleteByCommand(message)) return;
      final now=DateTime.now();
      final relative = photo == null ? parseRelativeRequest(message, now) : null;
      final creation = photo == null && !RegExp(r'\b(?:cancelar?|cancele|alterar?|altere|adiar?|exclu[ai]r?|apagar?|remov[ae]r?|listar?|quais|quando|concluir|mudar?|trocar?)\b',caseSensitive:false).hasMatch(message) && !message.contains('?') && !isListing(message);
      final daily = creation ? parseDailySeries(message,now) : null;
      if (creation && daily == null && dailyPattern.hasMatch(message)) {
        bot('Para criar a série, diga o horário e a duração. Exemplo: caminhar todos os dias às 18h por 30 dias.');
        return;
      }
      final dateOnly = creation && daily == null ? parseDateOnlyEvent(message,now) : null;
      AssistantResponse? online;
      if (daily == null && dateOnly == null && relative == null && await authorizeOnlineAI()) {
        online=await AssistantService.ask(message,now,
          imageBase64:photo==null ? null : base64Encode(photo),
          imageMimeType:mime,
          history:messages.skip(messages.length>8 ? messages.length-8 : 0)
            .map((m)=>{'role':m.$1 ? 'user' : 'assistant','text':m.$2}).toList(),
          reminders:reminders.map((r)=>r.toJson()).toList());
      }
      if (!mounted) return;
      if (online!=null) {
        if (online.intent=='list') {bot(upcomingSummary());return;}
        if (['update','cancel','complete'].contains(online.intent)) {
          await handleExistingReminder(online);return;
        }
        if (online.intent=='chat' || online.intent=='clarify') {
          bot(online.reply.isNotEmpty ? online.reply : 'Me conta um pouco mais?');
          return;
        }
      } else if (photo!=null) {
        bot('Recebi a foto, mas a inteligência artificial online ainda não respondeu. '
          'Verifique sua internet e tente novamente. O servidor já vem configurado no aplicativo.');
        return;
      } else if (isListing(message)) {
        bot(upcomingSummary());return;
      } else if (RegExp(r'^(oi|olá|ola|bom dia|boa tarde|boa noite|e aí|eai|tudo bem)[!?.\s]*$')
          .hasMatch(message.toLowerCase().trim())) {
        bot('Oi! 💜 Sou sua assistente de agendamentos. Posso ajudar a criar, '
          'consultar, alterar ou cancelar lembretes.');
        return;
      }
      final local=online==null ? (daily != null ? ParsedReminder(daily.title,daily.first) : (dateOnly ?? relative ?? parseReminder(message,now))) : null;
      final suggestions=<SuggestedReminder>[
        if (online!=null && online.reminders.isNotEmpty) ...online.reminders,
        if (online!=null && online.reminders.isEmpty && online.reminder!=null) online.reminder!,
        if (online==null && local!=null) SuggestedReminder(local.title,local.when),
      ];
      if (suggestions.isEmpty) {
        bot(online?.reply.isNotEmpty==true ? online!.reply :
          AssistantService.isAvailable
            ? 'O Gemini não respondeu agora. Tente novamente ou use um lembrete simples com data e horário.'
            : 'Posso organizar sua agenda. Para conversa livre e interpretação de fotos '
              'ou e-mails, é necessária uma conexão com a internet.');
        return;
      }
      final unique=<SuggestedReminder>[];
      for (final r in suggestions) {
        if (r.when.isAfter(now) &&
          !unique.any((x)=>x.title.toLowerCase()==r.title.toLowerCase() && x.when==r.when) &&
          !reminders.any((x)=>!x.done && x.title.toLowerCase()==r.title.toLowerCase() && x.when==r.when)) {
          unique.add(r);
        }
      }
      if (unique.isEmpty) {
        bot('Esses compromissos já estão cadastrados ou não têm data futura válida.');
        return;
      }
      final creditsNeeded=reminderCreditsNeeded(
        reminders.where((r)=>!r.done).length, unique.length);
      if (photo!=null || unique.length>1) {
        final details=unique.map((r)=>'• '+r.title+'\n  '+formatted(r.when)+
          (r.location.isEmpty ? '' : '\n  Local: '+r.location)).join('\n\n');
        final ok=await askConfirmation(
          'Agendar '+unique.length.toString()+' compromisso(s)?',
          details);
        if (!ok) {bot('Tudo bem. Não criei nenhum compromisso.');return;}
      }
      final added=<Reminder>[];
      final base=DateTime.now().microsecondsSinceEpoch.remainder(200000000);
      for (var i=0;i<unique.length;i++) {
        final r=unique[i];
        added.add(Reminder(base+i,r.title,r.when,
          location:r.location,
          dailyUntil:daily?.until, dateOnly:dateOnly!=null, previousDay:daily==null && relative==null && !DateUtils.isSameDay(r.when,now)));
      }
      setState(()=>reminders.addAll(added));
      await save();
      if (creditsNeeded>0 && !await AccountService.consumeCredits(creditsNeeded)) {
        setState(()=>reminders.removeWhere((r)=>added.any((a)=>a.id==r.id)));
        await save();
        bot('Encontrei '+unique.length.toString()+' compromissos, mas faltam créditos para '
          'ultrapassar o limite de 10 lembretes ativos. Conclua lembretes antigos ou assista '
          'a um anúncio premiado depois que a conta estiver configurada.');
        return;
      }
      final failures=<String>[];
      var approximate = false;
      for (final r in added) {
        try {
          final exact = await scheduleReminder(r,requestPermissions:true);
          if (!exact) approximate = true;
        } catch (error) {
          failures.add('${r.title} — ${alarmFailure(error)}');
        }
      }
      final report=added.map((r)=>'• '+r.title+'\n  '+displayDate(r)+
        (r.location.isEmpty ? '' : '\n  Local: '+r.location)+
        '\n  Aviso: '+r.alertLabel).join('\n\n');
      bot('✅ '+added.length.toString()+' compromisso(s) salvos na Agenda:\n\n'+report+
        (failures.isNotEmpty
          ? '\n\n⚠️ Falha ao programar os alarmes de: '+failures.join(', ')+
            '.'
          : approximate ? '\n\nAviso programado com horário aproximado pelo Android.' : '\n\nAviso programado.'));
    } catch (_) {
      bot('Não consegui concluir a solicitação. Confira a Agenda antes de tentar novamente.');
    } finally {
      if (mounted) setState(()=>sending=false);
    }
  }

  String displayDate(Reminder r) => r.dateOnly ? '${r.when.day}/${r.when.month}/${r.when.year}' : formatted(r.when);

  String formatted(DateTime d) =>
      '${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')} '
      '${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';

  Future<void> register() async {
    final entered = nameInput.text.trim();
    if (entered.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Digite seu nome para continuar.')));
      return;
    }
    if (!termsChecked) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('Leia e aceite os Termos de uso.')));
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('name', entered);
    await prefs.setString('terms_accepted_version', termsVersion);
    await prefs.setBool('show_test_ads', consentTestAds);
    await prefs.setString('terms_accepted_at',
        DateTime.now().toUtc().toIso8601String());
    if (mounted) setState(() {name = entered; termsAccepted=true;});
  }

  Future<void> testNotificationSound() async {
    try {
      await _ensureAlarmServicesInitialized();
      final android = alarms.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
      final allowed = await android?.requestNotificationsPermission();
        if (allowed == false) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Autorize as notificações do LembreAI no Android '
              'para ouvir os alertas sonoros.')));
          return;
        }
      await alarms.show(
        999000001, 'Teste de alerta do LembreAI',
        'Este é o aviso que aparece no horário do lembrete.',
        popupAlarm, payload: 'lembreai_alarm',
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Não foi possível tocar a notificação. '
          'Verifique o volume, o modo silencioso e as permissões.')));
    }
  }

  /// Diagnóstico rápido para o cliente, sem URLs e sem expor credenciais.
  Future<void> checkAiStatus() async {
    if (sending) return;
    if (!await authorizeOnlineAI()) return;
    if (!mounted) return;
    setState(() => sending = true);
    final health = await AssistantService.checkConnection();
    final response = health
        ? await AssistantService.ask('Oi, tudo bem? Responda brevemente em português.',
            DateTime.now())
        : null;
    if (!mounted) return;
    setState(() => sending = false);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(response != null ? 'Inteligência artificial ativa' :
            'Conexão indisponível'),
        content: Text(response != null
            ? 'O LembreAI conversou com o Gemini com sucesso.\n\n'
                '${response.reply.isEmpty ? 'Oi! Estou pronta para ajudar.' : response.reply}'
            : health
                ? 'O servidor respondeu, mas o Gemini não concluiu o teste. '
                  'Tente novamente mais tarde.'
                : 'Não conseguimos acessar o servidor agora. Confira sua internet e tente novamente.'),
        actions: [TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Entendi'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (name.isEmpty || !termsAccepted) {
      return Scaffold(body: SafeArea(child: Center(child: SingleChildScrollView(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: BrandLogo(size: 180)),
                const SizedBox(height: 12),
                Text('Bem-vindo ao LembreAI',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 14),
                const Text(
                  'Sua assistente pessoal para organizar compromissos e '
                  'lembrar do que é importante.',
                  textAlign: TextAlign.center),
                const SizedBox(height: 24),
                TextField(
                  controller: nameInput,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Seu nome completo',
                    border: OutlineInputBorder()),
                  onSubmitted: (_) => register(),
                ),
                const SizedBox(height: 16),
                const Text('Seus compromissos são salvos neste celular. '
                  'O Gemini já vem integrado ao aplicativo. '
                  'Na primeira conversa, você poderá autorizar o uso da IA online.'),
                const SizedBox(height: 16),
                Wrap(spacing:8,children:[
                  TextButton(onPressed:()=>showDocument(
                    'Termos de uso',appTerms),
                    child:const Text('Ler termos')),
                  TextButton(onPressed:()=>showDocument(
                    'Privacidade',privacySummary),
                    child:const Text('Privacidade')),
                ]),
                CheckboxListTile(
                  contentPadding:EdgeInsets.zero,
                  value:termsChecked,
                  title:const Text('Li e aceito os Termos de uso da versão beta.'),
                  subtitle:const Text('O uso da IA online será autorizado '
                    'separadamente, quando necessário.'),
                  onChanged:(v)=>setState(()=>termsChecked=v==true),
                  controlAffinity:ListTileControlAffinity.leading,
                ),
                CheckboxListTile(
                  contentPadding:EdgeInsets.zero,
                  value:consentTestAds,
                  title:const Text('Ver anúncios de teste na versão beta'),
                  subtitle:const Text('Opcional. São anúncios de demonstração do Google, '
                    'não remunerados e não personalizados.'),
                  onChanged:(v)=>setState(()=>consentTestAds=v==true),
                  controlAffinity:ListTileControlAffinity.leading,
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: register, child: const Text('Começar')),
              ],
            ),
          ),
        ),
      ))));
    }
    return Scaffold(
      appBar: AppBar(
        toolbarHeight:72,
        titleSpacing:16,
        title: const Row(children:[
          ExcludeSemantics(child:BrandLogo(size:40)), SizedBox(width:10),
          Flexible(child: FittedBox(fit:BoxFit.scaleDown, alignment:Alignment.centerLeft,
            child:Text('LembreAI',style:TextStyle(fontSize:25,fontWeight:FontWeight.w700)))),
        ]),
        actions:[
          IconButton(tooltip:'Minha conta',icon:const Icon(Icons.account_circle_outlined),
            onPressed:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>const AccountScreen()))),
          PopupMenuButton<String>(tooltip:'Mais opções',onSelected:(action){
            switch(action){
              case 'updates': checkUpdates(); break;
              case 'plans': showPlans(); break;
              case 'preferences': showPreferences(); break;
              case 'status': checkAiStatus(); break;
            }
          },itemBuilder:(_)=>[
            const PopupMenuItem(value:'preferences',child:Text('Preferências')),
            PopupMenuItem(value:'updates',enabled:!updateBusy,child:const Text('Verificar atualizações')),
            PopupMenuItem(value:'plans',child:Text(personalBetaUnlimited?'Beta gratuita':'Planos e limites')),
            const PopupMenuItem(value:'status',child:Text('Testar conversa com IA')),
          ]),
        ]),
      body: page == 0 ? Column(children: [
        if(availableUpdate != null)
          MaterialBanner(
            leading:const Icon(Icons.system_update_alt),
            content:Text('Versão ${availableUpdate!.version} disponível!'),
            actions:[
              TextButton(
                onPressed:updateBusy?null:installAvailableUpdate,
                child:const Text('ATUALIZAR AGORA'),
              ),
              TextButton(
                onPressed:()=>setState(()=>availableUpdate=null),
                child:const Text('Depois'),
              ),
            ],
          ),
        if(updateBusy && downloadProgress>0)
          LinearProgressIndicator(value:downloadProgress),

        Expanded(child: ListView.builder(
          controller:chatScroll,
          padding: const EdgeInsets.all(16), itemCount: messages.length,
          itemBuilder: (context, i) {
            final msg = messages[i];
            return Align(
              alignment: msg.$1 ? Alignment.centerRight : Alignment.centerLeft,
              child: Card(elevation:0,margin:const EdgeInsets.symmetric(vertical:5),
                shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18)),
                color: msg.$1 ? const Color(0xff51358c) : const Color(0xff292532),
                child: Padding(padding: const EdgeInsets.all(14),
                  child: Text(msg.$2))),
            );
          },
        )),
        SafeArea(child: Padding(padding: const EdgeInsets.all(8),
          child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (attachedPhoto!=null) Padding(
              padding: const EdgeInsets.only(bottom:8),
              child: Row(children: [
                ClipRRect(borderRadius:BorderRadius.circular(8),
                  child: Image.memory(attachedPhoto!,height:54,width:54,fit:BoxFit.cover)),
                const SizedBox(width:10),
                Expanded(child:Text(attachedName??'Foto anexada',
                  maxLines:1,overflow:TextOverflow.ellipsis)),
                IconButton(tooltip:'Remover foto',icon:const Icon(Icons.close),
                  onPressed:()=>setState(() {
                    attachedPhoto=null;attachedMime=null;attachedName=null;
                  })),
              ]),
            ),
            Row(children: [
              PopupMenuButton<ImageSource>(tooltip:'Adicionar imagem',enabled:!sending,
                icon:const Icon(Icons.add_circle_outline),onSelected:addPhoto,
                itemBuilder:(_)=>const [
                  PopupMenuItem(value:ImageSource.gallery,child:Text('Escolher da galeria')),
                  PopupMenuItem(value:ImageSource.camera,child:Text('Fotografar')),
                ]),
              IconButton(tooltip:'Ditar lembrete', icon:const Icon(Icons.mic_outlined),
                onPressed:listening || sending ? null : dictateReminder),
              Expanded(child: TextField(controller: input,
                onSubmitted: (_) => send(),
                decoration: const InputDecoration(
                  hintText: 'Seu lembrete…',
                  border: OutlineInputBorder()))),
              IconButton.filled(tooltip:'Enviar',onPressed: sending ? null : send,
                icon: const Icon(Icons.send)),
            ]),
          ]))),
      ]) : ListView(padding:const EdgeInsets.fromLTRB(12,16,12,24),children: [
        ListTile(title: Text('Meus lembretes',style:Theme.of(context).textTheme.headlineSmall),
          subtitle: const Text('Compromissos futuros têm um aviso na véspera. Séries diárias tocam no horário combinado.'),
          trailing: IconButton(
            tooltip: 'Testar alerta na tela',
            icon: const Icon(Icons.volume_up_outlined),
            onPressed: testNotificationSound,
          ),
        ),
        if(reminders.isEmpty) const Padding(padding:EdgeInsets.all(20),
          child:Text('Sua agenda está vazia. Envie seu primeiro lembrete pelo chat.')),
        for (final r in reminders)
          Card(key:ValueKey(r.id),color:const Color(0xff24202e),elevation:0,child:ListTile(

            trailing:IconButton(tooltip:'Excluir lembrete',icon:const Icon(Icons.delete_outline),
              onPressed:()=>deleteReminder(r)),

            title: Text(r.title),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(displayDate(r)),
                if (r.location.isNotEmpty) Text('Local: '+r.location),
                Text(r.alertLabel),
              ],
            ),
            leading:Checkbox(value:r.done,
              onChanged: (value) async {
              setState(() => r.done = value ?? false);
              await save();
              if (r.done) {
                await cancelReminder(r);
              } else {
                try { await scheduleReminder(r, requestPermissions: true); }
                catch (_) {
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Habilite as notificações e '
                    'os alarmes para receber avisos sonoros.')));
                }
              }
            }),
          )),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: page, onDestinationSelected: (v) => setState(() => page = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.event_note), label: 'Agenda'),
        ],
      ),
    );
  }
}
