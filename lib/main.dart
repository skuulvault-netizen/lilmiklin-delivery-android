import 'dart:math';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
final db = Supabase.instance.client;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  }
  runApp(const LilMiklinDeliveryApp());
}
class LilMiklinDeliveryApp extends StatelessWidget {
  const LilMiklinDeliveryApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Golden Trust Enterprise', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2457A6)), useMaterial3: true),
    home: supabaseUrl.isEmpty || supabaseAnonKey.isEmpty ? const SetupPage() : const AuthGate(),
  );
}
class SetupPage extends StatelessWidget {
  const SetupPage({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: Padding(
    padding: EdgeInsets.all(24), child: Text('Build configuration is incomplete. Set SUPABASE_URL and SUPABASE_ANON_KEY in Codemagic.', textAlign: TextAlign.center))));
}
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: db.auth.onAuthStateChange,
    builder: (context, snapshot) => db.auth.currentSession == null ? const StaffSignInPage() : const DeliveryHomePage());
}
class StaffSignInPage extends StatefulWidget {
  const StaffSignInPage({super.key});
  @override
  State<StaffSignInPage> createState() => _StaffSignInPageState();
}
class _StaffSignInPageState extends State<StaffSignInPage> {
  final email = TextEditingController(), password = TextEditingController();
  bool busy = false;
  String? error;
  @override
  void dispose() { email.dispose(); password.dispose(); super.dispose(); }
  Future<void> signIn() async {
    setState(() { busy = true; error = null; });
    try {
      await db.auth.signInWithPassword(email: email.text.trim(), password: password.text);
      final s = await db.from('staff').select('active').eq('user_id', db.auth.currentUser!.id).maybeSingle();
      if (s == null || s['active'] != true) {
        await db.auth.signOut();
        throw const AuthException('This account is not an active staff account.');
      }
    } on AuthException catch (e) { if (mounted) setState(() => error = e.message); }
    catch (_) { if (mounted) setState(() => error = 'Sign-in failed. Check your details and connection.'); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(body: SafeArea(child: Center(child: SingleChildScrollView(
    padding: const EdgeInsets.all(24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Icon(Icons.local_shipping_outlined, size: 64, color: Color(0xFF2457A6)),
      const SizedBox(height: 16), const Text('Golden Trust Enterprise', textAlign: TextAlign.center, style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
      const Text('Owner & Delivery Staff Portal', textAlign: TextAlign.center), const SizedBox(height: 30),
      TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Staff email', border: OutlineInputBorder())),
      const SizedBox(height: 14), TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder())),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
      const SizedBox(height: 20), FilledButton(onPressed: busy ? null : signIn, child: Text(busy ? 'Signing in…' : 'Sign in')),
      const SizedBox(height: 16), const Text('Authorized Golden Trust Enterprise owner and staff only. Customers do not sign in.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
    ]))))));
}
class DeliveryHomePage extends StatefulWidget {
  const DeliveryHomePage({super.key});
  @override
  State<DeliveryHomePage> createState() => _DeliveryHomePageState();
}
class _DeliveryHomePageState extends State<DeliveryHomePage> {
  bool loading = true, owner = false;
  String? error;
  List<Map<String,dynamic>> deliveries = [], staff = [];
  final statuses = const ['pending','assigned','accepted','picked_up','on_the_way','delivered','failed','cancelled'];
  String newCode() => List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  Future<void> sendCustomerSms(String phone, String message) async {
    final recipient = phone.trim();
    if (recipient.isEmpty) return;
    try {
      final response = await db.functions.invoke('mnotify', body: {
        'action': 'send', 'recipient': recipient, 'message': message,
      });
      final data = Map<String, dynamic>.from(response.data as Map);
      if (data['success'] != true) throw Exception(data['error'] ?? 'SMS was not accepted');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delivery saved, but customer SMS failed: $e')),
        );
      }
    }
  }
  @override
  void initState() { super.initState(); load(); }
  String label(String s) => s.replaceAll('_',' ').split(' ').map((p) => p.isEmpty ? p : p[0].toUpperCase()+p.substring(1)).join(' ');
  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final uid = db.auth.currentUser!.id;
      final me = await db.from('staff').select('is_owner,active').eq('user_id',uid).maybeSingle();
      if (me == null || me['active'] != true) throw Exception('Your staff account is inactive. Contact the owner.');
      owner = me['is_owner'] == true;
      final rows = owner
        ? await db.from('deliveries').select().order('created_at',ascending:false)
        : await db.from('deliveries').select().eq('worker_id',uid).order('created_at',ascending:false);
      deliveries = List<Map<String,dynamic>>.from(rows);
      if (owner) staff = List<Map<String,dynamic>>.from(await db.from('staff').select('user_id,name,is_owner,active').eq('active',true).order('name'));
    } catch(e) { error = e.toString().replaceFirst('Exception: ',''); }
    finally { if(mounted) setState(() => loading = false); }
  }
  Future<void> changeStatus(Map<String,dynamic> d,String s) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final data = <String,dynamic>{'status':s,'updated_at':now};
    if(s=='accepted') data['accepted_at']=now;
    if(s=='picked_up') data['picked_up_at']=now;
    if(s=='delivered') data['delivered_at']=now;
    if(s=='failed') data['failed_at']=now;
    try { await db.from('deliveries').update(data).eq('id',d['id']); await sendCustomerSms((d['phone']??'').toString(), 'Golden Trust Enterprise: Your delivery status is now '+label(s)+'.'); await load(); }
    catch(e) { if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Update failed: '+e.toString()))); }
  }
  Future<void> createDelivery() async {
    final key=GlobalKey<FormState>();
    final customer=TextEditingController(), phone=TextEditingController(), address=TextEditingController(), items=TextEditingController(), notes=TextEditingController();
    String? worker;
    await showDialog(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:const Text('New delivery'),
      content:SingleChildScrollView(child:Form(key:key,child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextFormField(controller:customer,decoration:const InputDecoration(labelText:'Customer name'),validator:(v)=>v==null||v.trim().isEmpty?'Enter customer name':null),
        TextFormField(controller:phone,keyboardType:TextInputType.phone,decoration:const InputDecoration(labelText:'Phone number')),
        TextFormField(controller:address,decoration:const InputDecoration(labelText:'Delivery address'),validator:(v)=>v==null||v.trim().isEmpty?'Enter address':null),
        TextFormField(controller:items,decoration:const InputDecoration(labelText:'Items / order details')),
        DropdownButtonFormField<String>(value:worker,decoration:const InputDecoration(labelText:'Assign staff'),items:staff.map((s)=>DropdownMenuItem(value:s['user_id'].toString(),child:Text((s['name']??'Staff').toString()))).toList(),onChanged:(v)=>refresh(()=>worker=v)),
        TextFormField(controller:notes,decoration:const InputDecoration(labelText:'Notes (optional)')),
      ]))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        FilledButton(onPressed:() async {
          if(!key.currentState!.validate()) return;
          try {
            await db.from('deliveries').insert({
              'customer':customer.text.trim(),'phone':phone.text.trim(),'address':address.text.trim(),
              'items':items.text.trim(),'status':worker==null?'pending':'assigned','worker_id':worker,
              'pickup_verification_code':newCode(),'delivery_verification_code':newCode(),
              'assigned_by':db.auth.currentUser!.id,'assigned_at':worker==null?null:DateTime.now().toUtc().toIso8601String(),'notes':notes.text.trim()
            });
            await sendCustomerSms(phone.text, 'Golden Trust Enterprise: Your delivery request has been received. We will update you as it progresses.');
            if(ctx.mounted) Navigator.pop(ctx);
            await load();
          } catch(e) { if(ctx.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Save failed: '+e.toString()))); }
        },child:const Text('Save delivery'))
      ],
    )));
    customer.dispose();phone.dispose();address.dispose();items.dispose();notes.dispose();
  }
  Future<void> assign(Map<String,dynamic> d) async {
    String? worker=d['worker_id']?.toString();
    await showDialog(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(
      title:const Text('Assign delivery'),
      content:DropdownButtonFormField<String>(value:staff.any((s)=>s['user_id'].toString()==worker)?worker:null,decoration:const InputDecoration(labelText:'Delivery staff'),items:staff.map((s)=>DropdownMenuItem(value:s['user_id'].toString(),child:Text((s['name']??'Staff').toString()))).toList(),onChanged:(v)=>refresh(()=>worker=v)),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        FilledButton(onPressed:() async {
          try {
            await db.from('deliveries').update({'worker_id':worker,'status':worker==null?'pending':'assigned','assigned_by':db.auth.currentUser!.id,'assigned_at':DateTime.now().toUtc().toIso8601String(),'updated_at':DateTime.now().toUtc().toIso8601String(),'pickup_verification_code':d['pickup_verification_code']??newCode(),'delivery_verification_code':d['delivery_verification_code']??newCode()}).eq('id',d['id']);
            if(ctx.mounted) Navigator.pop(ctx); await load();
          } catch(e) { if(ctx.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Assignment failed: '+e.toString()))); }
        },child:const Text('Save assignment'))
      ],
    )));
  }
  Future<void> showQr(Map<String,dynamic> d) async {
    await showDialog(context:context,builder:(ctx)=>AlertDialog(
      title:Text('Verification QR — '+(d['customer']??'Delivery').toString()),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('Pickup verification'),
        QrImageView(data:(d['pickup_verification_code']??'').toString(),size:180),
        const SizedBox(height:12),
        const Text('Delivery handover verification'),
        QrImageView(data:(d['delivery_verification_code']??'').toString(),size:180),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))],
    ));
  }
  Future<void> scanVerification() async {
    final token=await Navigator.push<String>(context,MaterialPageRoute(builder:(_)=>const DeliveryQrScanner()));
    if(token==null || token.isEmpty) return;
    try {
      final uid=db.auth.currentUser!.id;
      final rows=await db.from('deliveries').select().eq('worker_id',uid);
      final found=List<Map<String,dynamic>>.from(rows).where((d)=>d['pickup_verification_code']==token || d['delivery_verification_code']==token).toList();
      if(found.isEmpty) throw Exception('QR code is not for one of your assigned deliveries.');
      final d=found.first;
      final now=DateTime.now().toUtc().toIso8601String();
      if(d['pickup_verification_code']==token) {
        await db.from('deliveries').update({'pickup_verified_at':now,'status':'picked_up','picked_up_at':now,'updated_at':now}).eq('id',d['id']);
      } else {
        if(d['pickup_verified_at']==null) throw Exception('Pickup must be verified before delivery handover.');
        await db.from('deliveries').update({'delivery_verified_at':now,'status':'delivered','delivered_at':now,'updated_at':now}).eq('id',d['id']);
      }
      await sendCustomerSms((d['phone']??'').toString(), 'Golden Trust Enterprise: Your delivery has been '+(d['pickup_verification_code']==token?'picked up.':'delivered successfully.') );
      await load();
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('QR verified for '+(d['customer']??'delivery').toString()+'.')));
    } catch(e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Verification failed: '+e.toString().replaceFirst('Exception: ',''))));
    }
  }
  Future<void> openNotifications() async {
    await Navigator.push(context,MaterialPageRoute(builder:(_)=>const DeliveryNotificationsPage()));
  }
  Future<void> openPerformance() async {
    await Navigator.push(context,MaterialPageRoute(builder:(_)=>DeliveryPerformancePage(deliveries:deliveries,staff:staff)));
  }
  Future<void> maps(String address) async {
    final uri=Uri.parse('https://www.google.com/maps/search/?api=1&query='+Uri.encodeComponent(address));
    if(!await launchUrl(uri,mode:LaunchMode.externalApplication)&&mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not open Maps.')));
  }
  Future<void> call(String phone) async {
    if(!await launchUrl(Uri(scheme:'tel',path:phone))&&mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Could not start call.')));
  }
  @override
  Widget build(BuildContext context) {
    final active=deliveries.where((d)=>!['delivered','cancelled','failed'].contains(d['status'])).length;
    final done=deliveries.where((d)=>d['status']=='delivered').length;
    return Scaffold(
      appBar:AppBar(title:const Text('Golden Trust Enterprise'),actions:[IconButton(tooltip:'Notifications',onPressed:openNotifications,icon:const Icon(Icons.notifications_outlined)),if(owner) IconButton(tooltip:'Staff performance',onPressed:openPerformance,icon:const Icon(Icons.assessment_outlined)),if(!owner) IconButton(tooltip:'Scan verification QR',onPressed:scanVerification,icon:const Icon(Icons.qr_code_scanner)),IconButton(onPressed:load,icon:const Icon(Icons.refresh)),IconButton(onPressed:()=>db.auth.signOut(),icon:const Icon(Icons.logout))]),
      floatingActionButton:owner?FloatingActionButton.extended(onPressed:createDelivery,icon:const Icon(Icons.add),label:const Text('New delivery')):null,
      body:loading?const Center(child:CircularProgressIndicator()):error!=null?Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[Text(error!,textAlign:TextAlign.center),FilledButton(onPressed:load,child:const Text('Retry'))]))):
      RefreshIndicator(onRefresh:load,child:ListView(padding:const EdgeInsets.fromLTRB(16,12,16,90),children:[
        Text(owner?'Owner dashboard':'My assigned deliveries',style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold)),
        const SizedBox(height:12),
        Row(children:[Expanded(child:StatCard('Total',deliveries.length.toString(),Icons.inventory_2_outlined)),Expanded(child:StatCard('Active',active.toString(),Icons.local_shipping_outlined)),Expanded(child:StatCard('Delivered',done.toString(),Icons.check_circle_outline))]),
        const SizedBox(height:18),const Text('Deliveries',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),const SizedBox(height:8),
        if(deliveries.isEmpty) const Card(child:Padding(padding:EdgeInsets.all(24),child:Text('No deliveries yet.',textAlign:TextAlign.center))),
        ...deliveries.map((d)=>DeliveryCard(item:d,owner:owner,staff:staff,statuses:statuses,label:label,onStatus:(s)=>changeStatus(d,s),onAssign:()=>assign(d),onCall:()=>call((d['phone']??'').toString()),onMap:()=>maps((d['address']??'').toString()),onQr:()=>showQr(d))),
      ])),
    );
  }
}
class StatCard extends StatelessWidget {
  const StatCard(this.title,this.value,this.icon,{super.key});
  final String title,value; final IconData icon;
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon,color:const Color(0xFF2457A6)),const SizedBox(height:6),Text(value,style:const TextStyle(fontSize:21,fontWeight:FontWeight.bold)),Text(title,style:const TextStyle(fontSize:11))])));
}
class DeliveryCard extends StatelessWidget {
  const DeliveryCard({super.key,required this.item,required this.owner,required this.staff,required this.statuses,required this.label,required this.onStatus,required this.onAssign,required this.onCall,required this.onMap,required this.onQr});
  final Map<String,dynamic> item; final bool owner; final List<Map<String,dynamic>> staff; final List<String> statuses;
  final String Function(String) label; final ValueChanged<String> onStatus; final VoidCallback onAssign,onCall,onMap,onQr;
  @override
  Widget build(BuildContext context) {
    final status=(item['status']??'pending').toString();
    final matches=staff.where((s)=>s['user_id'].toString()==(item['worker_id']??'').toString());
    final worker=matches.isEmpty?null:matches.first;
    return Card(margin:const EdgeInsets.only(bottom:10),child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[Expanded(child:Text((item['customer']??'Customer').toString(),style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold))),Chip(label:Text(label(status),style:const TextStyle(fontSize:11)))]),
      if((item['phone']??'').toString().isNotEmpty) Text('Phone: '+item['phone'].toString()),
      if((item['address']??'').toString().isNotEmpty) Text('Address: '+item['address'].toString()),
      if((item['items']??'').toString().isNotEmpty) Text('Items: '+item['items'].toString()),
      if(owner) Text('Assigned to: '+(worker?['name']?.toString()??(item['worker_id']==null?'Unassigned':'Staff member'))),
      if((item['notes']??'').toString().isNotEmpty) Text('Notes: '+item['notes'].toString()),
      const SizedBox(height:8),
      Wrap(spacing:8,children:[
        if((item['phone']??'').toString().isNotEmpty) OutlinedButton.icon(onPressed:onCall,icon:const Icon(Icons.call,size:16),label:const Text('Call')),
        if((item['address']??'').toString().isNotEmpty) OutlinedButton.icon(onPressed:onMap,icon:const Icon(Icons.map_outlined,size:16),label:const Text('Open map')),
        if(owner) OutlinedButton.icon(onPressed:onAssign,icon:const Icon(Icons.person_add_alt_1,size:16),label:const Text('Assign')),
        if(owner && (item['pickup_verification_code']??'').toString().isNotEmpty) OutlinedButton.icon(onPressed:onQr,icon:const Icon(Icons.qr_code,size:16),label:const Text('Show QR codes')),
      ]),
      const SizedBox(height:8),
      DropdownButtonFormField<String>(value:statuses.contains(status)?status:'pending',decoration:const InputDecoration(labelText:'Update delivery status',border:OutlineInputBorder(),isDense:true),items:statuses.map((s)=>DropdownMenuItem(value:s,child:Text(label(s)))).toList(),onChanged:(s){if(s!=null) onStatus(s);}),
    ])));
  }
}

class DeliveryQrScanner extends StatefulWidget {
  const DeliveryQrScanner({super.key});
  @override
  State<DeliveryQrScanner> createState()=>_DeliveryQrScannerState();
}
class _DeliveryQrScannerState extends State<DeliveryQrScanner> {
  bool handled=false;
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Scan delivery QR')),
    body:MobileScanner(onDetect:(capture){
      if(handled) return;
      final value=capture.barcodes.isEmpty?null:capture.barcodes.first.rawValue;
      if(value!=null && value.isNotEmpty){handled=true;Navigator.pop(context,value);}
    }),
  );
}
class DeliveryNotificationsPage extends StatefulWidget {
  const DeliveryNotificationsPage({super.key});
  @override
  State<DeliveryNotificationsPage> createState()=>_DeliveryNotificationsPageState();
}
class _DeliveryNotificationsPageState extends State<DeliveryNotificationsPage> {
  bool loading=true;
  String? error;
  List<Map<String,dynamic>> rows=[];
  @override
  void initState(){super.initState();load();}
  Future<void> load() async {
    try {
      final data=await db.from('delivery_notifications').select().eq('user_id',db.auth.currentUser!.id).order('created_at',ascending:false).limit(100);
      rows=List<Map<String,dynamic>>.from(data);
    } catch(e){error=e.toString();}
    if(mounted)setState(()=>loading=false);
  }
  Future<void> markRead(Map<String,dynamic> row) async {
    await db.from('delivery_notifications').update({'is_read':true}).eq('id',row['id']);
    await load();
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Notifications')),
    body:loading?const Center(child:CircularProgressIndicator()):
      error!=null?Center(child:Text(error!)):
      rows.isEmpty?const Center(child:Text('No notifications yet.')):
      ListView.builder(itemCount:rows.length,itemBuilder:(ctx,i){
        final r=rows[i];
        return ListTile(leading:Icon(r['is_read']==true?Icons.notifications_none:Icons.notifications_active),
          title:Text((r['title']??'Notification').toString()),
          subtitle:Text((r['message']??'').toString()),
          trailing:r['is_read']==true?const Icon(Icons.check,color:Colors.green):TextButton(onPressed:()=>markRead(r),child:const Text('Mark read')));
      }),
  );
}
class DeliveryPerformancePage extends StatelessWidget {
  const DeliveryPerformancePage({super.key,required this.deliveries,required this.staff});
  final List<Map<String,dynamic>> deliveries,staff;
  @override
  Widget build(BuildContext context){
    final stats=staff.map((s){
      final id=s['user_id'].toString();
      final assigned=deliveries.where((d)=>d['worker_id'].toString()==id).toList();
      final completed=assigned.where((d)=>d['status']=='delivered').length;
      final failed=assigned.where((d)=>d['status']=='failed').length;
      return {'name':(s['name']??'Staff').toString(),'total':assigned.length,'completed':completed,'failed':failed,'active':assigned.length-completed-failed-assigned.where((d)=>d['status']=='cancelled').length};
    }).toList();
    return Scaffold(appBar:AppBar(title:const Text('Staff performance')),body:ListView(padding:const EdgeInsets.all(16),children:[
      const Text('Delivery performance',style:TextStyle(fontSize:23,fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      const Text('Figures are based on deliveries visible to the owner.'),
      const SizedBox(height:12),
      if(stats.isEmpty) const Text('No active staff found.'),
      ...stats.map((s)=>Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(s['name'].toString(),style:const TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
        const SizedBox(height:6),
        Text('Assigned: '+s['total'].toString()+'   Delivered: '+s['completed'].toString()),
        Text('Failed: '+s['failed'].toString()+'   Active: '+s['active'].toString()),
      ])))),
    ]));
  }
}
