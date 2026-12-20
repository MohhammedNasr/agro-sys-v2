import 'package:agronova/core/finance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'projects_test.dart' show projectSample,launch,tap;

void main(){
 for(final lang in ['en','ar']){
  testWidgets('WIP preview, variation and month checklist in $lang',(t)async{
   final sample=projectSample()..['ppm_available']=true;
   final calls=<String>[];
   Data? preview;
   final codes=['01','00','100002','010','0005','00','00'];
   await launch(t,sample,narrow:lang=='ar',language:lang,request:(a,b)async{
    calls.add(a);
    if(a=='load')return sample;
    if(a=='ppm_load')return <String,dynamic>{
     'controls':true,'features':[],
     'tasks':[{'project_id':'p','id':'t1','project':'AGRO','name':'Install'}],
     'portfolio':[{'project_id':'p','actual':600000,'wip':360000}],
     'funding':[{'project_id':'p','recognized':4000000}],
     'holds':[{'movement':77,'project_id':'p','task_id':'t1','source':'AP-12','day':'2026-01-01','original':600000,'held':360000,'available':0,'eligible':120000,'released':240000,'asset':codes}],
    };
    if(a=='pc_preview'){
     expect(b['amount'],'120000');expect(b['kind'],'recognize');expect(b['movement'],77);
     preview={'request':b,'effect':{'source':'AP-12','debit':codes,'credit':codes,'amount':120000,'before':360000,'after':240000}};
     return preview;
    }
    if(a=='pc_apply'){expect(b['preview'],preview);return <String,dynamic>{'journal':987};}
    if(a=='pc_check')return <String,dynamic>{'as_of':'2026-01-31','period_issues':['drafts'],'drafts':1,'operational_issues':['delivery'],'financial_issues':['unfinished']};
    fail(a);
   });
   await tap(t,'project-open-p');
   await tap(t,'project-tab-ppm');
   expect(find.textContaining('37,600.00'),findsOneWidget);
   await tap(t,'ppm-tab-wip');
   await tap(t,'pc-recognize-77');
   final field=find.byKey(const ValueKey('pc-reason'));
   await t.ensureVisible(field);
   await t.enterText(field,'Acceptance 445');
   await t.pumpAndSettle();
   await tap(t,'pc-preview');
   expect(calls.contains('pc_apply'),isFalse);
   await tap(t,'pc-apply');
   expect(calls.where((x)=>x=='pc_apply').length,1);
   expect(find.textContaining('987'),findsOneWidget);
   await tap(t,'ppm-tab-closing');
   expect(t.widget<FilledButton>(find.byKey(const ValueKey('pc-close_month'))).onPressed,isNull);
   expect(find.textContaining('(1)'),findsOneWidget);
   await tap(t,'ppm-tab-variations');
   await tap(t,'pc-variation');
   expect(find.byKey(const ValueKey('pc-quantity')),findsOneWidget);
   expect(find.textContaining('10,000.00'),findsOneWidget);
   expect(t.takeException(),isNull);
  });
 }
}
