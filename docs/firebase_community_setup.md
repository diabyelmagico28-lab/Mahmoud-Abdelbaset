# إعداد مجتمع DeutschMeister المجاني (Firebase Spark)

تعمل شاشة المجتمع (`CommunityScreen`) تلقائيًا في **وضع المعاينة المحلي** إذا لم تُمرَّر إعدادات Firebase، وتتحوّل مباشرةً للاتصال الحي بـ **Firebase Spark المجاني (بدون فيزا)** عند تمرير القيمتَين وقت البناء.

## الخطوات (دقيقتان — مجاني 100%)
1. افتح https://console.firebase.google.com واضغط **Create a project**.
2. اختر اسمًا للمشروع (مثل `deutschmeister-community`) وتابع بالخطة المجانية **Spark**.
3. من القائمة الجانبية:
   - **Build → Authentication → Sign-in method** → فعّل **Anonymous**.
   - **Build → Firestore Database → Create database** → اختر وضع **Production mode** وأقرب منطقة (مثل `europe-west3`).
4. افتح تبويب **Rules** في Firestore، والصق محتوى الملف [`docs/firestore.rules`](firestore.rules)، ثم اضغط **Publish**.
5. من **Project Settings (علامة الترس) → General** انسخ:
   - **Project ID**
   - **Web API Key**

## التشغيل أو البناء مع تفعيل المجتمع الحي
مرّر القيمتَين عبر `--dart-define` (لا تضع أي مفتاح داخل الكود):

```bash
flutter build apk --release \
  --dart-define=DM_FIREBASE_PROJECT_ID=YOUR_PROJECT_ID \
  --dart-define=DM_FIREBASE_API_KEY=YOUR_WEB_API_KEY
```

> **ملاحظة:** المكالمات الصوتية المجانية (WebRTC) يمكن إضافتها فوق نفس قاعدة البيانات كخطوة تالية بعد تفعيل المشروع الحي.
