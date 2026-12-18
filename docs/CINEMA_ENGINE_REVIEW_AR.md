# تقرير مراجعة محرك السينما — Aram TV

- الفرع المقصود: feature/anisfm-commentary
- commit الأساس الصارم: 6be2f784f61fcbc471b74026e93037cced4d360f
- مستودع الإضافات المفحوص: Abodabodd/re-3arabi
- حالة شجرة المستودع التي تمت مراجعتها: 61cce83a33c1676a3ca55642228af6d324d129e1
- العدد المسجل: 39 مصدرًا.
- عدد موصلات Dart الفعلية في الأساس: 2 (akwam وdima-toon).
- النتيجة الصريحة: لا يدعي التقرير أن المصادر الـ39 تعمل. المصدران اللذان لهما موصل Dart فقط قابلان للاستخدام من محرك السينما؛ البقية غير مكتملة أو غير مدعومة.

## ما فُحص

تمت مراجعة سجل cinemaProviders وموصلات Dart الحالية ودورة تفاصيل/تشغيل السينما واختبارات الموصلات وشجرة الإضافات الأصلية. الإضافات الأصلية مكتوبة لـ CloudStream/Kotlin وليست مكتبات Dart جاهزة للنقل آليًا. تختلف في انتقاء صفحات النتائج والبحث وواجهات API/POST وCookies وReferer وتحديات الحماية وتحليل المواسم والحلقات واستخراج روابط المشغلات.

## حالة المصادر الـ39

| المعرّف | الموقع وآلية الأصل | حالة Aram TV | السبب |
|---|---|---|---|
| 3isk | https://3esk.onl؛ HTML بانتقاءات بحث وصفحات خاصة | غير مدعوم | لا يوجد موصل Dart |
| 5tv | https://5tv.rest؛ User-Agent وReferer وCookies وحل حماية عبر WebView | غير مكتمل | يلزم نقل الجلسة والحماية بشكل مستقل |
| aflaam | https://aflaam.com؛ أقسام وبطاقات وتفاصيل HTML | غير مدعوم | لا يوجد موصل Dart |
| asia2tv | https://ww1.asia2tv.pw؛ قوائم الدراما الآسيوية وبحث HTML خاص | غير مدعوم | لا يوجد موصل Dart |
| akwam | https://akwam.ss؛ قوائم وتفاصيل ومواسم وحلقات وصفحات تنزيل/مشاهدة وسيرفرات متداخلة | مدعوم بموصل Dart | توجد دورة Dart فعلية مع تحقق وتشخيص |
| alooytv | https://fitnur.com/alooytv؛ صفحات ديناميكية وحلقات ومواسم | غير مدعوم | لا يوجد موصل Dart |
| anime3rb | https://anime3rb.com؛ Cookies وCSRF وLivewire POST للبحث | غير مكتمل | ليس بحث WordPress عامًا؛ يلزم نقل تدفق POST والجلسة |
| anime-phoenix | https://anime-phoenix.com؛ GET/POST وCookies/Referer وحل Cloudflare | غير مكتمل | حل الجلسة والحماية غير موجود في Dart |
| anime4up | https://w1.anime4up.rest؛ Cookies وحل حماية ومستخرجات Mega/Universal خارجية | غير مكتمل | سلسلة استخراج المشغل الأصلية لم تُنقل |
| animerco | https://gat.animerco.org؛ تفاصيل وحلقات ومستخرجون خارجيون | غير مدعوم | لا يوجد موصل Dart |
| animerift | API خاص في الإضافة الأصلية | غير مكتمل | يحتاج API موثقًا ومصادقة صالحة |
| animewitcher | https://animewitcher.com؛ HTML ونتائج خاصة بالمصدر | غير مدعوم | لا يوجد موصل Dart |
| brstej | https://hd1.brstej.com؛ قوائم وبطاقات مسلسلات وحلقات | غير مدعوم | لا يوجد موصل Dart |
| carateen | https://carateen.tv؛ API/JSON للتصنيفات والحلقات وترويسات خاصة | غير مدعوم | لا يوجد موصل Dart |
| cee | https://cee.buzz؛ JSON API تحت /api/android | غير مكتمل | يحتاج موصل API مستقلًا واختبارات الشبكة |
| cimaclub | https://cimacub.com؛ فئات وبحث وبطاقات خاصة | غير مدعوم | لا يوجد موصل Dart |
| cimalight | https://r.cimalight.co؛ HTML وCookies وCloudflareSolver | غير مكتمل | حل الحماية والجلسة غير موجود في Dart |
| cinemana | https://cinemana.shabakaty.cc؛ API خاص بالتطبيق وقيد شبكة مذكور في المصدر | غير مكتمل | لا يوجد موصل API Dart؛ قد يكون محدود الشبكة |
| dima-toon | https://www.dima-toon.com؛ WordPress grid وبحث وصفحة حلقة وvideo/source | مدعوم بموصل Dart | يوجد موصل Dart فعلي للكرتون والحلقات |
| egywatch | https://rn62mwg.com/egywatchapp/public/api؛ API | غير مكتمل | الإضافة تحتوي مفاتيح نائبة؛ لا توجد بيانات اتصال صالحة |
| egydead | https://egydead.life/؛ Cookies وUser-Agent وCloudflare وUniversalExtractor | غير مكتمل | يجب نقل الجلسة وحل الروابط الخارجية |
| elif | https://n.elif.news؛ HTML وتحديات حماية وتطبيق Cookies | غير مكتمل | دعم الحماية غير موجود في Dart |
| eshek | https://qeseh.net؛ قوائم وبحث وتفاصيل واستخراج خارجي | غير مدعوم | لا يوجد موصل Dart |
| faselhd | https://web11118x.faselhdx.life؛ CookieJar وUser-Agent ديناميكي وإعادة محاولة Cloudflare | غير مكتمل | إدارة الجلسة والحماية والمشغلات لم تُنقل |
| krmzy | https://krmzi.org؛ محددات صفحات مع CloudflareKiller | غير مكتمل | النقل لم يشمل البحث والتفاصيل والمشغل |
| larozatv | https://laroza1.skin؛ أقسام وبحث مع Referer وUser-Agent | غير مدعوم | لا يوجد موصل Dart |
| lodynet | https://lodynet.watch؛ API بحث مخصص وصفحات بيانات | غير مدعوم | لا يوجد موصل Dart |
| mycima | https://mycima.recipes؛ إعادة توجيه نطاق وترويسات/POST وصفحات تفاصيل واستخراج | غير مدعوم | لا يوجد موصل Dart |
| shahid4u | https://shahheed4u.co/؛ ملفات Provider/تفاصيل واستخراج منفصلة | غير مدعوم | لا يوجد موصل Dart |
| shahidwbas | https://w30.shahidwbas.tv؛ بحث AJAX POST وصفحات HTML | غير مدعوم | لا يوجد موصل Dart |
| topcinema | https://web8.topcinema.cam؛ GET/POST وCloudflareKiller | غير مكتمل | تدفق الحماية والبحث والمشغل غير منقول |
| tuktukcima | https://tuktukhd.com؛ قوائم وبحث ومواسم ومشغلات خارجية | غير مدعوم | لا يوجد موصل Dart |
| tuniflex-blog | https://ttunflix.blogspot.com؛ Blogger JSON feeds وتحليل المشاركات والمواسم | غير مدعوم | يحتاج موصل Blogger ومشغلًا مستقلًا |
| tuniflix | https://tuniflix.site؛ تصنيفات وبطاقات أفلام ومسلسلات | غير مدعوم | لا يوجد موصل Dart |
| viu | https://www.viu.com؛ mobile API ورمز بوابة وواجهة playback | غير مكتمل | يحتاج API/auth صالحًا وتنفيذًا متوافقًا مع شروط الخدمة |
| vodu | https://movie.vodu.me؛ قوائم HTML وترويسات خاصة وملاحظة قيد المنطقة | غير مكتمل | لا يوجد موصل Dart؛ قد تكون المنطقة قيدًا |
| wecima | https://wecima.lifestyle؛ CloudflareKiller وCookie cf_clearance | غير مكتمل | إدارة الحماية والجلسة غير منقولة |
| witanime | https://witanime.site؛ CookieJar ومحللات Videa/Mega وحماية | غير مكتمل | سلسلة الاستخراج الخارجية لم تُنقل |
| youtube | https://www.youtube.com؛ مسار API/استخراج خاص وليس كتالوج أفلام تقليديًا | غير مكتمل | لا يوجد موصل Dart متكامل؛ يلزم تكامل متوافق بدل نسخ بيانات جلسة |

## تغييرات الحزمة

1. فصل تحقق الوسائط عن تحليل HTML الخاص بالمصدر عبر CinemaPlaybackResolutionEngine.
2. التعامل مع أخطاء Range و401/403/405/416 بوصفها فشل فحص لا حكمًا قاطعًا على الرابط، إذا كان المرشح مستخرجًا صراحة من عنصر video/source أو عنوان وسائط.
3. رفض صفحات HTML وتحديات الحماية وتمرير User-Agent وReferer وCookie للمشغل.
4. إضافة تشخيصات للفشل وحدود زمنية لاستخراج الرابط وتهيئة المشغل.
5. تسجيل حالة جميع المصادر الـ39 وعدم إعلان المصدر مدعومًا دون موصل Dart فعلي.

## حدود الإثبات

- لم تثبت اختبارات تشغيل حقيقي لكل المواقع الـ39. سبعة وثلاثون مصدرًا لا تملك موصل Dart في الأساس الذي تمت مراجعته.
- لا يمكن ضمان تشغيل رابط مؤقت منتهي الصلاحية أو جلسة غير صالحة أو صفحة تتطلب تحديًا/شبكة خاصة.
- يجب أن تنجح اختبارات Flutter والبناء عبر GitHub Actions بعد التطبيق قبل اعتبار الحزمة ناجحة في CI.
