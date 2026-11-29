# SuvdDent Mobile Functional

Энэ багц нь **бодит Gmail SMTP** ашиглана. Өмнөх Functional Windows, Academic болон синтетик Mobile ZIP-ийг дарж задлахгүй. Өмнөх өгөгдлийн санг ашиглахгүй. Анхны асаалтаар тусдаа сан үүснэ. Үзүүлэх нэр, утас болон эмнэлгийн мэдээлэл зохиомол байна; имэйл хүлээн авах хүн зөвхөн өөрийн зөвшөөрсөн хаягаа оруулна.

## Асаах (Windows)

1. ZIP-ийг шинэ хавтсанд бүрэн задла. .NET 10 **ASP.NET Core Runtime**, Node.js 24 LTS, Cloudflare-ийн албан ёсны `cloudflared` PATH-д байна. Cloudflared зөвхөн нийтийн горимд хэрэгтэй.
2. Өмнө нь Gmail тохируулсан **ижил Windows хэрэглэгчээр** PowerShell нээ. `START_MOBILE_FUNCTIONAL.cmd` байгаа хавтсанд:
   ```powershell
   .\START_MOBILE_FUNCTIONAL.cmd -LocalOnly
   ```
   `http://127.0.0.1:7359/` зөвхөн тухайн laptop дээр нээгдэнэ. Бэлэн болсон ч энэ нь Gmail inbox хүргэлтийн нотолгоо биш.
3. Ctrl+C дарж локал горимыг хаагаад:
   ```powershell
   .\START_MOBILE_FUNCTIONAL.cmd
   ```
   Зөвхөн бодитоор шалгасан нийтийн HTTPS амжилттай бол түр URL, PNG/SVG QR зам гарна. Демо хандалтын PIN-ийг зөвшөөрсөн хүнд тусад нь өгнө; QR-д PIN байхгүй. Боломжтой бол PowerShell-д `-AllowedRecipient` параметрээр зөвшөөрөгдсөн нэг имэйлийг сонго.
4. Утсаараа мобайл дата ашиглан QR нээ. Android Chrome эсвэл iPhone Safari дээр PIN → Бүртгүүлэх → имэйлээр ирсэн 6 оронтой код → нэвтрэх. Үйлчилгээ сонгож цаг авахаас **өмнө** «Миний мэдээлэл → Мэдэгдлийн тохиргоо» хэсэгт имэйл мэдэгдэлд зөвшөөрөл өг. Захиалах, шилжүүлэх, цуцлах бүрийн бодит имэйлийг Inbox/Spam-оос шалга. Имэйл хаяг, OTP болон PIN-ийг тайлан, лог, дэлгэцийн зурагт бүү оруул.

## Gmail тохиргоо хэрхэн ашиглагдах вэ?

Launcher нь төслийн **өмнөх .NET User Secrets** доторх зөвхөн `Email:Host`, `Email:Port`, `Email:Username`, `Email:From`, `Email:Password` утгуудыг тухайн Windows хэрэглэгчийн профайлаас уншина. Өөр URL, SQLite, JWT, PostgreSQL, SMTP тохиргоог хуулдаггүй. Host `smtp.gmail.com`, port `587`, STARTTLS болон сертификатын шалгалт заавал. Sender/From нь нэг хаяг байна. Нууц зөвхөн API дэд процессод дамжина; ZIP, команд, URL, QR, логт орохгүй.

`[SMTP_CONFIG]` гарвал DentalApi төслийн **Manage User Secrets** хэсэгт дээрх түлхүүрүүд байгаа эсэхийг өөрийн компьютер дээр шалга; утгыг чатад бүү хуваалц. Google-ийн [App Password заавар](https://support.google.com/accounts/answer/185833). `-UseEnvironmentSmtp` нь нууцыг урьдчилан процессын нууц орчинд ачаалдаг итгэмжлэгдсэн операторын хувилбар; PowerShell-ийн түүхэнд бичиж тохируулахгүй. Энэ багц Gmail нууцыг үүл рүү хуулдаггүй.

## Хугацаа ба өгөгдөл

Quick Tunnel URL 4 цаг хүртэлх түр үзүүлэн. Цонх, laptop эсвэл интернэт зогсоход холбоос унтарна. Дахин асаахад шинэ холбоос, шинэ QR гарна. Үүнийг A3 постерт байнгын QR гэж хэвлэхгүй. Санг `%LOCALAPPDATA%\SuvdDent\MobileFunctional\data` дахь энэ багцын эзэмшлийн тусгаарласан хавтсанд хадгална; өөр хавтас ашиглах бол `-DataDirectory` заана. Өмнөх санг сонгож болохгүй. Эрүүл мэндийн бодит мэдээлэл оруулахгүй; үзүүлэн дууссаны дараа дотоод хуулбарыг хадгалах эсэхээ хяна.

Тогтмол URL-д эзэмшигчийн зөвшөөрсөн Wi-Fi-аас үл хамаарах байршуулалт, Gmail нууцын найдвартай хадгалалт, өгөгдөл устгах бодлого хэрэгтэй. [Azure App Service F1](https://azure.microsoft.com/en-us/pricing/details/app-service/linux/) болон [SMTP 587](https://learn.microsoft.com/en-us/troubleshoot/azure/virtual-network/troubleshoot-outbound-smtp-connectivity)-ийг судалсан; үнэгүй квот, idle унтралт, бүртгэлийн шалгуураас шалтгаалан баталгаатай байршуулалт биш. Байнгын холбоос огт үүсгээгүй.
