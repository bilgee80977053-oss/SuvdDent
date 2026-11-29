# SuvdDent: Windows дээр бодит имэйлээр шалгах

## 1. Сургалтын багц ба бодит имэйл хоёр тусдаа

- **Сургалтын ZIP:** ZIP-ийг бүрэн задлаад `START_WINDOWS.cmd` нээнэ. Python 3.8+, .NET 10 ASP.NET Core Runtime, Edge эсвэл Chrome хэрэгтэй. Апп зөвхөн тухайн компьютерт ажиллана. `@example.invalid` хаяг, зохиомол нэр, `0000xxxx` утас ашиглана. Код консолд гарна; Gmail рүү илгээхгүй. Консолыг дэлгэцийн бичлэгт бүү оруул.
- **Порт завгүй бол:** launcher боломжтой үед эзэмшигчийн нэр ба PID-г
  харуулна. Танихгүй процессыг хаах хэрэггүй. Өмнөх сургалтын цонх үнэхээр
  ажиллаж байвал тэр цонхонд Ctrl+C дарна. Өөр апп портыг ашиглаж байвал
  задалсан хавтсаас `START_WINDOWS.cmd --api-port 2518 --web-port 9357`
  ажиллуулж, `http://127.0.0.1:9357`-г нээнэ. Апп API-ийн портыг
  launcher-аас өөрөө авна. Нэг хэрэглэгч хоёр сургалтын багцыг зэрэг асаахгүй.
- **Gmail туршилт:** эх кодоос тусдаа Development backend + Flutter Web ажиллуулна. Энэ горим сургалтын ZIP эсвэл production байршуулалт биш. Зөвхөн өөрийн зөвшөөрсөн тестийн имэйл, зохиомол өвчтөний мэдээлэл ашиглана.

## 2. Gmail тохиргоо

`backend/DentalApi` төслийн одоо хадгалсан .NET User Secrets-ийг ашиглана. Worktree өөр байсан ч `UserSecretsId` ижил тул өмнөх тохиргоог дахин хадгалах шаардлагагүй. Шаардлагатай түлхүүрүүд:

| Түлхүүр | Утга |
| --- | --- |
| `Email:Host` | `smtp.gmail.com` |
| `Email:Port` | `587` (апп STARTTLS-ийг заавал ашиглана) |
| `Email:Username`, `Email:From` | Тестэд зөвшөөрсөн Gmail илгээгч |
| `Email:Password` | Өмнө нь User Secrets-д хадгалсан App Password |
| `Jwt:Key`, `PlatformJwt:Key` | Хоёр давхцахгүй, тус бүр хамгийн багадаа 32 байтын нууц түлхүүр |
| `PlatformJwt:Issuer`, `PlatformJwt:Audience` | Клиникийн JWT-ээс ялгаатай утгууд |
| `Seed:AdminPhone`, `Seed:AdminPassword` | Зөвхөн тусгаарласан туршилтын клиникийн админ |

Нууц үгийг чат, PowerShell-ийн командын түүх, зураг, `appsettings*.json` эсвэл GitHub-д бүү оруул. Зөвхөн өөрийн компьютерт, төслийн **Manage User Secrets** засварлагчаас өөрчилнө. SMTP сервер имэйлийг хүлээн авсан хариу нь inbox-д орсон нотолгоо биш.

## 3. Тусдаа локал backend асаах

.NET 10 SDK болон Flutter SDK бэлэн байх ёстой. Сургалтын багцын цонхоо хаана. Доорх командыг эх кодын үндсэн хавтсанд, шинэ PowerShell цонхонд ажиллуулна. Энэ нь бүр шинээр үүсгэсэн түр хавтас дахь SQLite файлыг ашиглана; PostgreSQL болон одоо байгаа өгөгдлийн санг ашиглахгүй. Зөвхөн энэ синтетик сангийн migration ажиллана.

```powershell
dotnet dev-certs https --trust
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('SuvdDent-Gmail-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $fixture | Out-Null
$env:DOTNET_ENVIRONMENT = 'Development'
$env:ASPNETCORE_ENVIRONMENT = 'Development'
$env:Database__Provider = 'Sqlite'
$env:ConnectionStrings__Default = 'Data Source=' + (Join-Path $fixture 'gmail-test.db')
$env:AllowedHosts = 'localhost'
$env:Cors__AllowedOrigins__0 = 'http://localhost:7357'
$env:ForwardedHeaders__Enabled = 'false'
$env:Notifications__WorkerEnabled = 'true'
$env:Notifications__Sms__Enabled = 'false'
$env:AppointmentEmail__Enabled = 'true'
dotnet run --project .\backend\DentalApi --no-launch-profile --urls 'https://localhost:7235'
```

Хоёр дахь цонхонд `Invoke-RestMethod https://localhost:7235/health` ажиллуулна.
7235 өөр аппад ашиглагдаж байвал `Get-NetTCPConnection -State Listen -LocalPort 7235`
командаар `OwningProcess` дугаарыг харж болно. Танихгүй аппыг зогсоохгүй.
Өөр API порт сонговол `--urls`, health хаяг, Flutter-ийн
`NEXORA_API_BASE_URL` гурвыг ижил портоор солино. Вэб портыг өөрчилбөл
`--web-port`, браузерын хаяг, CORS-ийн `AllowedOrigins__0`-г ижилсүүлнэ.
Эрүүл төлөв гарсны дараа эх кодын үндсэн хавтсаас:

```powershell
Set-Location .\mobile
flutter pub get --enforce-lockfile
flutter run -d web-server --web-hostname localhost --web-port 7357 `
  --dart-define=NEXORA_API_BASE_URL=https://localhost:7235 --dart-define=NEXORA_CLINIC_ID=1
```

Chrome эсвэл Edge-ээр `http://localhost:7357` нээнэ. `1` нь шинээр
үүсгэсэн SQLite сангийн эхний клиникийн жишээ ID. Клиникийн бүртгэл
байхгүй бол синтетик `Seed` тохиргоо зөв эсэхийг шалгана; одоо байгаа
өгөгдлийн сан руу шилжиж болохгүй.

## 4. Баталгаажуулах дараалал

1. Зохиомол нэр, утсаар бүртгүүлнэ. Үнэхээр мэйл авах өөрийн зөвшөөрсөн тестийн хаягаа оруулна.
2. Халхалсан имэйл хаягаа шалгаж, **Код авах** дээр дарна. Inbox (шаардвал Spam)-оос зургаан оронтой кодыг олоод, аппад оруулна. Зөв кодоор идэвхжсэний дараа нэвтрэхийг шалгана. OTP-г чат, лог, зурагт бүү тавь.
3. Захиалгын имэйлд тестийн клиникт зохиомол үйлчилгээ, эмч, сул цаг хэрэгтэй. Шинэ сан бодит мэт харагдах жишээ үйлчилгээ автоматаар нэмэхгүй. Өвчтөн **Мэдэгдлийн тохиргоо** дээр имэйлээ зөвшөөрсний дараа л хадгалсан захиалга, шилжүүлэлт, цуцлалтад мэйл дараалалд орно. Тус бүрийг ирсэн хайрцагт үнэхээр ирсэн эсэхээр тэмдэглэнэ.

Асаалт бүтэлгүйтвэл `Program.cs`-ийн хамгийн доод мөр биш, алдааны хамгийн
эхний тайлбар болон `InnerException`-ийг үзнэ. Тусламж авахдаа зөвхөн
алдааны төрлийг ба нууц утга, имэйлгүй тайлбарыг хуваалцаарай. Сургалтын
ZIP-ийн хувьд `START_WINDOWS.cmd --diagnostics` нь аль шатанд зогссоныг
харуулна. Нууц үг, OTP гардаг консолыг бүхлээр нь бүү илгээ.
