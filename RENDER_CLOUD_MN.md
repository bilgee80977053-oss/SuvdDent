# SuvdDent: Render дээрх сургалтын үзүүлэн

Энэ хувилбар зөвхөн сургалтын зориулалттай. Үндсэн Windows багц, өмнөх өгөгдлийн сан, SMTP тохиргоонд өөрчлөлт орохгүй. Бодит өвчтөний нэр, утас, эмчилгээний мэдээлэл ашиглахгүй. OTP болон мэдэгдэл хүлээн авах зөвшөөрөлтэй имэйл хаягийг л нэмнэ.

## Render тохиргоо

1. Hobby workspace-д төлбөрийн хэрэгсэл бүү холбо. Web Service **Free** байна. Neon Console-д шинэ, хоосон сургалтын төслийн `production`-оос `suvddent-demo` branch үүсгээд түүнд `suvddent_cloud_demo` нэртэй шинэ database, тусад нь үүсгэсэн эзэмшигч role сонго. Эх branch-д бодит мэдээлэл байвал clone хийхгүй, харин тусдаа цоо шинэ Free project хэрэглэнэ. Connect цонхонд сургалтын branch/DB-г сонгож **Connection pooling Off** болгоод PostgreSQL URL авна. `-pooler` хост болон өөр DB нэрийг апп хүлээж авахгүй. Neon-ийн TLS сертификат, hostname-ийг шалгана.
2. Web Service: repository `bilgee80977053-oss/SuvdDent`, branch `feature/suvd-dent-render-cloud`, Language/Runtime **Docker**, Dockerfile Path `./Dockerfile.cloud`, Docker Build Context `.`, Health Check Path `/health`, Auto-Deploy **Off**.
3. Үйлчилгээний яг оноосон `https://...onrender.com` URL-ийг төгсгөлд `/`-гүй `SUVDDENT_PWA_ORIGIN`-д тавина. Нэр давхацсанаас URL-д дагавар нэмэгдсэн бол яг заасан хаягийг тавиад дахин build хийнэ. Энэ ганц хувьсагч Docker build-д хэрэгтэй бөгөөд нууц биш.

| Environment key | Тохируулах утга |
| --- | --- |
| `SUVDDENT_CLOUD_DATABASE_URL` | Neon-ийн сургалтын DB-ийн **direct (unpooled) PostgreSQL URL**. Render Postgres-ийг сонгосон тохиолдолд зөвхөн **Internal Database URL**. |
| `SUVDDENT_CLOUD_BOOTSTRAP` | Анхны үүсгэлтэд л `CREATE_ISOLATED_DEMO_ONLY`. DB бэлэн болсон хойно устгана. |
| `SUVDDENT_CLOUD_ALLOWED_RECIPIENTS` | Зөвшөөрсөн хаягууд, `;`-ээр тусгаарлана. Хамгийн ихдээ 10. |
| `SUVDDENT_CLOUD_DEMO_PIN` | Тусдаа үүсгэсэн санамсаргүй 24–96 үсэг/тоо; QR-д оруулахгүй. |
| `Jwt__Key` | 32-аас дээш байт, санамсаргүй утга. |
| `PlatformJwt__Key` | Дээрхээс өөр 32-аас дээш байтын санамсаргүй утга. |
| `Email__GmailApi__ClientId` | Gmail OAuth client ID. |
| `Email__GmailApi__ClientSecret` | Gmail OAuth client secret. |
| `Email__GmailApi__RefreshToken` | Gmail OAuth refresh token. |
| `Email__GmailApi__Sender` | OAuth зөвшөөрөл өгсөн илгээгчийн Gmail хаяг. |

Нууц утгыг Render dashboard-д өөрөө оруулна. Build argument болгон илээр оруулах, постер/QR, GitHub, чат, дэлгэцийн зургаар хуваалцахгүй. Хувьсагчдын жишээ утгад ч бодит credential ашиглахгүй. Node launcher нь нууцыг зөвхөн дотоод API process руу дамжуулна.

## Gmail API

1. [Google Cloud Console](https://console.cloud.google.com/)-ийн тусдаа project's API library-гаас Gmail API-г идэвхжүүлнэ. OAuth consent: External, Testing; **илгээгч** хаягаа Test users-д оруулна. Хүлээн авагчид Google OAuth-д нэвтрэх шаардлагагүй.
2. OAuth client `Web application` үүсгэж, Authorized redirect URI-д `https://developers.google.com/oauthplayground` нэмнэ.
3. [OAuth Playground](https://developers.google.com/oauthplayground)-ийн тохиргоонд **Use your own OAuth credentials** сонгоно. Зөвхөн `https://www.googleapis.com/auth/gmail.send` scope-ийг зөвшөөрч, кодыг token-оор солино. Refresh token-ийг Render-д оруулна; access token эсвэл Gmail App Password ашиглахгүй.
4. Google-ийн External/Testing refresh token ихэвчлэн 7 хоногийн хүчинтэй. Нийтийн production OAuth зөвшөөрөл болон тасралтгүй ажиллагаа энэ багцад баталгаажаагүй.

## Баталгаажуулах дараалал

- Deploy Live гэж гарах, HTTPS `/health` нь `Ready` болон 200 буцаах, нүүрэнд PIN асуухыг шалгана. Хаягийн гадуур нэвтрэх болон API PIN-гүй ажиллах ёсгүй.
- Гар утасны browser-оос PIN оруулаад, зөвшөөрсөн inbox-оо нээлттэй байлган зохиомол нэр/утсаар бүртгүүлнэ. Ирсэн 6 оронтой кодоор 120 секундэд баталгаажуулна. Тусдаа баталгаажсан имэйлээ шалгана.
- Нэвтэрч, цагийн имэйл мэдэгдэл идэвхжүүлээд, ирээдүйн өдөрт цаг захиална. Ирсэн имэйлээ шалгаад цаг шилжүүлэх, цуцлах үйлдлийг давтан баталгаажуулна. Туршилтын дараа PIN-ээ хаана.
- Хүлээн авсан мэйлээс OTP, хувийн хаяг, бусад нууц утга харагдахгүй болгон байж нотолгоо хуваалцана.
- HTTPS холбоос болон утасны ажиллагааг баталгаажуулсны дараа QR-ийг үүсгэнэ. QR-д PIN, нууц, түр URL оруулахгүй.

[Render Free](https://render.com/docs/free): laptop-оос хамаарахгүй, гэхдээ 15 минут идэвхгүй бол үйлчилгээ унтаж, дараагийн удаа ойролцоогоор 1 минут хүлээнэ. Render Postgres Free 30 хоногийн дараа дуусдаг; Neon Free нь өөрийн сарын тооцоолол, хадгалалтын хязгаартай. URL нь түр туннел шиг солигдохгүй боловч үйлчилгээ, OAuth болон DB нь байнгын баталгаатай биш. Демо process дахин асвал PIN session болон тухайн мөчид үргэлжилж буй OTP-ийн хугацаатай token хүчингүй болж болно. Хэрэглэгч, захиалга зэрэг DB-д хадгалсан мэдээлэл үүнээс болж устахгүй.
