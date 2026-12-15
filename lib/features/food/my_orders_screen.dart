import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

const _ink = Color(0xFF381421);
const _wine = Color(0xFF742C40);
const _gold = Color(0xFFFFD68A);
const _green = Color(0xFF18794E);
const _muted = Color(0xFF756970);
const _bg = Color(0xFFF8F5F6);
String _money(dynamic v) { final n = num.tryParse('$v') ?? 0; return '\u20B9${n.isFinite ? n.ceil() : 0}'; }
String _status(Map<String,dynamic> d) => (d['status'] ?? 'unknown').toString().trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
bool _done(Map<String,dynamic> d) => const {'delivered','completed','cancelled','canceled','rejected','refunded','failed'}.contains(_status(d));
String _label(String s) => s.split('_').where((x)=>x.isNotEmpty).map((x)=>x[0].toUpperCase()+x.substring(1)).join(' ');
String _date(dynamic v) { final d = v is Timestamp ? v.toDate().toLocal() : DateTime.tryParse('$v')?.toLocal(); if(d==null)return ''; return '${d.day}/${d.month}/${d.year}'; }
List<Map<String,dynamic>> _items(Map<String,dynamic> d) { final v=d['items']; return v is List ? v.whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList(): []; }
String _restaurant(Map<String,dynamic> d) { final names=_items(d).map((x)=>(x['restaurantName']??'').toString()).where((x)=>x.isNotEmpty).toSet(); return names.isEmpty?'FASTever Order':names.join(', '); }
int _stage(String s) { if(const {'delivered','completed'}.contains(s))return 3; if(const {'picked_up','out_for_delivery','on_the_way','in_transit'}.contains(s))return 2; if(const {'confirmed','accepted','preparing','ready','ready_for_pickup','cooking'}.contains(s))return 1; return 0; }

class MyOrdersScreen extends StatefulWidget {
  const MyOrdersScreen({super.key});
  @override State<MyOrdersScreen> createState()=>_MyOrdersScreenState();
}
class _MyOrdersScreenState extends State<MyOrdersScreen> {
  final _auth=FirebaseAuth.instance.authStateChanges();
  @override Widget build(BuildContext context)=>Scaffold(
    backgroundColor:_bg,
    appBar:AppBar(backgroundColor:_ink,foregroundColor:Colors.white,title:const Text('My Orders',style:TextStyle(fontWeight:FontWeight.w800)),elevation:0),
    body:StreamBuilder<User?>(stream:_auth,builder:(context,s){
      if(s.hasError)return const Center(child:Text('Unable to verify your login.'));
      if(s.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator(color:_wine));
      final u=s.data; if(u==null)return const Center(child:Text('Please sign in to view your orders.'));
      return _History(key:ValueKey(u.uid),uid:u.uid);
    }),
  );
}
class _History extends StatefulWidget {
  final String uid; const _History({super.key,required this.uid});
  @override State<_History> createState()=>_HistoryState();
}
class _HistoryState extends State<_History> {
  int _limit=30; int _tab=0;
  late Stream<QuerySnapshot<Map<String,dynamic>>> _stream;
  Stream<QuerySnapshot<Map<String,dynamic>>> _query()=> FirebaseFirestore.instance.collection('order_status').where('userId',isEqualTo:widget.uid)
    .orderBy('timestamp',descending:true).limit(_limit).snapshots(includeMetadataChanges: true);
  @override void initState(){super.initState();_stream=_query();}
  void _reload({bool more=false}){setState((){if(more)_limit+=30;_stream=_query();});}
  @override Widget build(BuildContext context)=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:_stream,builder:(context,s){
    if(s.hasError)return Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.cloud_off_rounded,size:48,color:_muted),const SizedBox(height:12),const Text('Unable to load orders'),TextButton(onPressed:()=>_reload(),child:const Text('Retry'))])));
    if(!s.hasData)return const Center(child:CircularProgressIndicator(color:_wine));
    final docs=s.data!.docs; final active=docs.where((d)=>!_done(d.data())).toList(); final completed=docs.where((d)=>_done(d.data())).toList(); final visible=_tab==0?active:completed;
    return Column(children:[
      Container(width:double.infinity,padding:const EdgeInsets.fromLTRB(20,8,20,24),decoration:const BoxDecoration(gradient:LinearGradient(colors:[_ink,_wine]),borderRadius:BorderRadius.vertical(bottom:Radius.circular(26))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Your deliveries, in one place',style:TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.w800)),const SizedBox(height:8),Text('${active.length} active orders in loaded orders',style:const TextStyle(color:_gold,fontSize:13))])),
      Padding(padding:const EdgeInsets.all(16),child:Row(children:[_tabButton('Active Orders',0),const SizedBox(width:8),_tabButton('Completed Orders',1)])),
      if(s.data!.metadata.isFromCache)Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[const Expanded(child:Text('Cached order status - waiting for live updates.',style:TextStyle(color:_muted,fontSize:12))),TextButton(onPressed:()=>_reload(),child:const Text('Reconnect'))])),
      Expanded(child:ListView.builder(key:PageStorageKey(_tab),padding:const EdgeInsets.fromLTRB(16,0,16,24),itemCount:visible.length+1,itemBuilder:(context,i){
        if(i==visible.length)return Column(children:[if(visible.isEmpty)Padding(padding:const EdgeInsets.all(32),child:Column(children:[Icon(_tab==0?Icons.delivery_dining:Icons.receipt_long,size:58,color:_muted),const SizedBox(height:12),Text(_tab==0?'No active orders in loaded orders':'No completed orders in loaded orders',textAlign:TextAlign.center)])),if(docs.length>=_limit)OutlinedButton(onPressed:()=>_reload(more:true),child:const Text('Load more orders'))]);
        final doc=visible[i]; return _OrderCard(key:ValueKey(doc.id),data:doc.data(),id:doc.id,live:!s.data!.metadata.isFromCache);
      }))
    ]);
  });
  Widget _tabButton(String label,int i)=>Expanded(child:FilledButton(onPressed:()=>setState(()=>_tab=i),style:FilledButton.styleFrom(backgroundColor:_tab==i?_wine:Colors.white,foregroundColor:_tab==i?Colors.white:_ink,padding:const EdgeInsets.symmetric(vertical:14),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14))),child:FittedBox(fit:BoxFit.scaleDown,child:Text(label,maxLines:1,style:const TextStyle(fontWeight:FontWeight.w700)))));
}
class _OrderCard extends StatelessWidget {
  final Map<String,dynamic> data; final String id; final bool live;
  const _OrderCard({super.key,required this.data,required this.id,required this.live});
  @override Widget build(BuildContext context){
    final status=_status(data); final active=!_done(data); final successful=const {'delivered','completed'}.contains(status); final statusColor=successful?_green:const Color(0xFFB42318); final items=_items(data); final stage=_stage(status); final orderId=(data['orderId']??id).toString();
    return Container(margin:const EdgeInsets.only(bottom:16),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(22),border:Border.all(color:const Color(0xFFECE3E7))),clipBehavior:Clip.antiAlias,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(!active)Container(color:successful?const Color(0xFFEAF7EF):const Color(0xFFFFF0EE),padding:const EdgeInsets.symmetric(horizontal:16,vertical:12),child:Row(children:[Icon(successful?Icons.check_circle_rounded:Icons.info_outline_rounded,color:statusColor,size:20),const SizedBox(width:8),Expanded(child:Text(_label(status),style:TextStyle(color:statusColor,fontWeight:FontWeight.w800,fontSize:14)))])),
      if(active)Container(color:const Color(0xFFEAF7EF),padding:const EdgeInsets.symmetric(horizontal:16,vertical:12),child:Row(children:[const Icon(Icons.circle,color:_green,size:10),const SizedBox(width:8),Expanded(child:Text(live?'LIVE ORDER':'ORDER IN PROGRESS',style:const TextStyle(color:_green,fontSize:12,fontWeight:FontWeight.w800))),Flexible(child:Text(_label(status),textAlign:TextAlign.end,style:const TextStyle(color:_green,fontWeight:FontWeight.w700)))])),
      Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Container(width:48,height:48,decoration:BoxDecoration(color:const Color(0xFFFFF3DB),borderRadius:BorderRadius.circular(14)),child:const Icon(Icons.restaurant_rounded,color:_wine)),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_restaurant(data),style:const TextStyle(color:_ink,fontSize:17,fontWeight:FontWeight.w800)),const SizedBox(height:4),Text(_date(data['timestamp']??data['createdAt']),style:const TextStyle(color:_muted,fontSize:12))]))]),
        if(active)...[const SizedBox(height:22),Row(crossAxisAlignment:CrossAxisAlignment.start,children:[for(int i=0;i<4;i++)Expanded(child:Column(children:[Row(children:[Expanded(child:Container(height:2,color:i>0&&i<=stage?_green:Colors.transparent)),CircleAvatar(radius:15,backgroundColor:i<=stage?_green:const Color(0xFFF0E9EC),child:Icon([Icons.receipt_long,Icons.soup_kitchen,Icons.delivery_dining,Icons.check][i],size:17,color:i<=stage?Colors.white:_muted)),Expanded(child:Container(height:2,color:i<stage?_green:Colors.transparent))]),const SizedBox(height:8),Text(['Placed','Preparing','On the way','Delivered'][i],textAlign:TextAlign.center,style:TextStyle(fontSize:10,color:i<=stage?_green:_muted,fontWeight:FontWeight.w600))]))]),],
        const SizedBox(height:16),Text(items.map((x)=>"${x['quantity']??1} x ${x['name']??'Item'}").join('  \u2022  '),maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_muted,height:1.5)),const Divider(height:28),
        Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Order total',style:TextStyle(color:_muted,fontSize:12)),Text(_money(data['total']),style:const TextStyle(color:_ink,fontSize:24,fontWeight:FontWeight.w900))])),FilledButton.icon(onPressed:()=>_details(context,orderId,items),style:FilledButton.styleFrom(backgroundColor:_wine,foregroundColor:Colors.white),icon:const Icon(Icons.receipt_long,size:17),label:const Text('Details'))]),
      ]))
    ]));
  }
  void _details(BuildContext context,String orderId,List<Map<String,dynamic>> items){showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,backgroundColor:Colors.white,builder:(context)=>SafeArea(child:FractionallySizedBox(heightFactor:.85,child:ListView(padding:const EdgeInsets.fromLTRB(24,0,24,24),children:[
    const Text('Order details',style:TextStyle(fontSize:24,fontWeight:FontWeight.w800,color:_ink)),const SizedBox(height:8),SelectableText('Order ID: $orderId',style:const TextStyle(color:_muted)),Text('Status: ${_label(_status(data))}'),const Divider(height:32),
    for(final item in items)ListTile(contentPadding:EdgeInsets.zero,title:Text('${item['name']??'Item'}'),subtitle:Text('Quantity: ${item['quantity']??1}'),trailing:Text(_money((num.tryParse('${item['price']}')??0)*(num.tryParse('${item['quantity']}')??1)))),
    const Divider(height:32),const Text('Bill summary',style:TextStyle(fontSize:18,fontWeight:FontWeight.w800,color:_ink)),
    for(final e in {'Subtotal':'subtotal','Delivery fee':'deliveryFee','Platform fee':'platformFee','Tip':'tipAmount','Discount':'discount'}.entries)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Row(children:[Expanded(child:Text(e.key)),Text('${e.key=='Discount'?'- ':''}${_money(data[e.value])}') ])),
    const Divider(),Row(children:[const Expanded(child:Text('Total',style:TextStyle(fontWeight:FontWeight.w800,fontSize:18))),Text(_money(data['total']),style:const TextStyle(fontWeight:FontWeight.w900,fontSize:24,color:_wine))]),const SizedBox(height:8),const Text('Displayed amounts are rounded up. Actual billing amounts may differ.',style:TextStyle(fontSize:12,color:_muted)),const Divider(height:32),const Text('Delivery address',style:TextStyle(fontWeight:FontWeight.bold)),Text('${data['address']??''}'),const SizedBox(height:16),Text('Payment: ${data['payment']??''}'),
  ]))));}
}
