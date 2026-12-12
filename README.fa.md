<div dir="rtl">

# مدیر OmniRoute و Claude Code CLI

[English documentation](README.md)

**مرکز مدیریت ویندوزی برای نصب، نگهداری، مانیتورینگ، عیب‌یابی و بکاپ‌گیری از OmniRoute و Claude Code CLI**

[دریافت آخرین نسخه](https://github.com/mehrdadmb2/omniroute-claude-code-manager/releases/latest) · [گزارش باگ](https://github.com/mehrdadmb2/omniroute-claude-code-manager/issues) · [تاریخچه تغییرات](CHANGELOG.md)

</div>

---

## معرفی

این پروژه یک ابزار مستقل و غیررسمی مبتنی بر Windows PowerShell 5.1 است که مدیریت OmniRoute و Claude Code CLI را در یک محیط واحد قرار می‌دهد.

**نسخهٔ فعلی برنامه: `8.0.0`**

## قابلیت‌ها

- **مانیتورینگ زنده:** تشخیص نسخه و وضعیت Claude Code، OmniRoute، Node.js، npm، WinGet، Git for Windows، PowerShell و API محلی OmniRoute.
- **نصب WinGet-first:** اولویت نصب تازهٔ Claude Code با WinGet و تلاش مجدد محدود برای خطاهای موقت.
- **حفظ کانال نصب:** تلاش برای به‌روزرسانی Native، WinGet یا npm از همان کانال قبلی و کاهش نصب‌های تکراری.
- **روش‌های جایگزین معتبر:** دریافت باینری رسمی Claude با اعتبارسنجی SHA-256، Bootstrapهای رسمی و npm به‌عنوان مسیر نهایی سازگاری.
- **مدیریت جداگانهٔ مؤلفه‌ها:** نصب، به‌روزرسانی، نصب مجدد و حذف جداگانهٔ ابزارهای پشتیبانی‌شده.
- **بکاپ و ریستور:** Manifest، شمارش و اندازهٔ فایل‌ها، SHA-256، بکاپ ایمنی قبل از ریستور و تلاش برای بازگردانی در صورت شکست.
- **عیب‌یابی شبکه:** بررسی DNS و HTTPS سرویس‌های اصلی و ساخت گزارش JSON.
- **نصب یک‌کلیکی امن:** نصب بدون پرسش تعاملی با حفظ داده‌های کاربر و بدون اجرای حذف کامل.
- **لاگ و گزارش:** ثبت لاگ اجرا و گزارش‌های ساختاریافته برای بررسی خطاها.

## دانلود و اجرا

۱. وارد صفحهٔ [آخرین Release](https://github.com/mehrdadmb2/omniroute-claude-code-manager/releases/latest) شو.

۲. فایل `OmniRoute-Claude-Code-Manager-<version>.zip` و در صورت تمایل `SHA256SUMS.txt` را دانلود کن.

۳. ZIP را در یک پوشهٔ معمولی استخراج کن؛ برنامه را از پیش‌نمایش ZIP اجرا نکن.

۴. فایل `Run-Manager.cmd` را اجرا کن تا منوی اصلی و پنل مانیتورینگ باز شود.

۵. با کلید `R` مانیتور را تازه‌سازی کن.

برای نصب امن و بدون پرسش از `OneClick-Install.cmd` استفاده کن. فایل `Advanced-Manager.cmd` نیز منوی کامل را اجرا می‌کند.

### بررسی سلامت فایل دانلودشده

```powershell
Get-FileHash .\OmniRoute-Claude-Code-Manager-8.0.0.zip -Algorithm SHA256
```

هش را با خط مربوط به همان ZIP در `SHA256SUMS.txt` همان Release مقایسه کن.

## منوی اصلی

| گزینه | عملکرد |
|---:|---|
| 1 | نصب مجدد کامل با تأییدهای صریح و محافظت از بکاپ |
| 2 | نصب هوشمند یا تعمیر با حفظ اطلاعات کاربر |
| 3 | عیب‌یابی و بررسی نسخه‌ها |
| 4 | به‌روزرسانی یا نصب مجدد مؤلفه‌ها |
| 5 | حذف مؤلفه‌های انتخاب‌شده |
| 6 | تعمیر PATH کاربر فعلی |
| 7 | نصب هوشمند یک‌کلیکی |
| 8 | بررسی Runtime برنامهٔ OmniRoute |
| 9 | باز کردن داشبورد محلی در `http://127.0.0.1:20128` |
| 10 | اجرای Claude از طریق OmniRoute |
| 11 | مدیریت جداگانهٔ مؤلفه‌ها |
| 12 | بکاپ از اطلاعات کاربر |
| 13 | ریستور اطلاعات کاربر |
| 14 | عیب‌یابی شبکه |
| 15 | جزئیات مانیتور مؤلفه‌ها |
| R | تازه‌سازی مانیتور |

## مانیتورینگ مؤلفه‌ها

پنل وضعیت را از سیستم محلی تشخیص می‌دهد و برای نمایش اولیه به اینترنت نیاز ندارد.

| مؤلفه | اطلاعات نمایش‌داده‌شده |
|---|---|
| Claude Code | نسخه، مسیر اجرایی، کانال نصب و وضعیت PATH |
| OmniRoute | نسخه و قابل‌دسترسی بودن دستور |
| Node.js و npm | نسخه و قابل‌دسترسی بودن فرمان |
| WinGet | نسخه و دسترسی Package Manager |
| Git for Windows | نسخه؛ اختیاری اما برای Bash در Claude توصیه‌شده |
| PowerShell | نسخه و وضعیت سازگاری Host |
| OmniRoute API | وضعیت TCP روی `127.0.0.1:20128` |

**معنی رنگ‌ها:** سبز = آماده یا در دسترس؛ زرد = هشدار یا ابزار اختیاری؛ قرمز = نصب‌نشده، ناسازگار یا غیرقابل‌دسترسی؛ خاکستری = ابزار اختیاری نصب‌نشده. نسخه‌های پنل، نسخه‌های محلی هستند و الزاماً آخرین نسخهٔ اینترنتی را نشان نمی‌دهند.

## پیش‌نیازها

- ویندوز 10 یا 11 با Windows PowerShell نسخهٔ 5.1 یا بالاتر.
- اینترنت برای نصب، به‌روزرسانی و عیب‌یابی آنلاین.
- WinGet مسیر اصلی نصب تازهٔ Claude Code است.
- Node.js و npm برای مسیر نصب npm برنامهٔ OmniRoute لازم هستند؛ نصب Native یا WinGet کلاد کد به Node.js سیستم نیاز ندارد.
- Git for Windows اختیاری است اما برای استفاده از Bash در Claude Code توصیه می‌شود.
- نصب‌های کاربری معمولاً به Administrator نیاز ندارند؛ عملیات Machine-wide ممکن است درخواست دسترسی بالاتر کند.

این پروژه ابزار ویندوز است و برای macOS یا Linux طراحی نشده است.

## رفتار نصب Claude Code

برای نصب تازه، ابتدا WinGet با تلاش مجدد محدود برای خطاهای موقت امتحان می‌شود. اگر نسخهٔ مخزن WinGet از آخرین انتشار بالادستی عقب‌تر باشد اما نصب معتبر و قابل اجرا باشد، نصب پذیرفته و عقب‌بودن نسخه به‌صورت هشدار گزارش می‌شود. نسخهٔ سالم موجود نیز Downgrade نمی‌شود.

در صورت شکست WinGet، مسیرهای جایگزین شامل باینری رسمی نسخه‌دار با بررسی SHA-256، Bootstrap رسمی PowerShell، Bootstrap رسمی CMD و در نهایت npm هستند.

برای نصب‌های قبلی Native، WinGet و npm، برنامه تلاش می‌کند همان کانال نصب را حفظ کند. بدون مدیریت آگاهانهٔ ترتیب PATH، Native و WinGet را هم‌زمان نصب نکن.

خطای `403 Forbidden` لزوماً به معنی قطع بودن کل اینترنت نیست؛ ممکن است DNS، TCP و TLS برقرار باشند، اما CDN یا Proxy یک درخواست مشخص را رد کند.

## نصب دستی Claude Code

نصب‌کنندهٔ Native رسمی در PowerShell:

```powershell
irm https://claude.ai/install.ps1 | iex
```

پس از نصب، PowerShell را ببند و دوباره باز کن:

```powershell
claude --version
claude doctor
```

روش جایگزین WinGet:

```powershell
winget install Anthropic.ClaudeCode
winget upgrade Anthropic.ClaudeCode
```

از نصب هم‌زمان Native و WinGet خودداری کن، مگر اینکه مسیرهای اجرایی و اولویت PATH را مدیریت کنی.

## بکاپ و اطلاعات حساس

در صورت وجود، مسیرهای زیر می‌توانند در بکاپ قرار بگیرند:

- `%USERPROFILE%\.omniroute`
- `%APPDATA%\omniroute`
- `%USERPROFILE%\.claude`
- `%USERPROFILE%\.claude.json`
- `%USERPROFILE%\.local\share\claude`

Manifest بکاپ مسیرها، تعداد و اندازهٔ فایل‌ها و SHA-256 را ثبت می‌کند. در زمان ریستور ابتدا بکاپ ایمنی از اطلاعات فعلی گرفته می‌شود. قبل از ریستور، OmniRoute و Claude Code را ببند تا هم‌زمان در پوشه‌ها داده ننویسند.

> **هشدار امنیتی:** این مسیرها ممکن است شامل API Key، توکن ورود، اطلاعات احراز هویت، تاریخچهٔ مکالمات و داده‌های خصوصی باشند. بکاپ‌ها رمزنگاری‌شده نیستند؛ آن‌ها را در محل خصوصی و رمزنگاری‌شده نگهداری کن و هرگز به ریپوی عمومی ارسال نکن.

## لاگ‌ها و گزارش‌ها

محل فایل‌های برنامه:

```text
%USERPROFILE%\OmniRoute-ClaudeCode-Manager\
```

- `Logs\` — لاگ‌های زمان‌دار اجرا و پردازش‌های خارجی.
- `Reports\` — گزارش JSON عیب‌یابی، مانیتورینگ و نصب.
- `Temp\` — دانلودهای موقت و فایل‌های نصب اعتبارسنجی‌شده.
- `Backups\` — بکاپ اطلاعات کاربر و نسخه‌های ایمنی.

پیش از ارسال لاگ، نام کاربری، مسیرهای شخصی، نام مخازن خصوصی، اطلاعات سرویس‌دهنده و توکن‌ها را حذف یا مخفی کن.

## GitHub Actions و انتشار خودکار

مخزن دو Workflow مستقل دارد:

### CI — `.github/workflows/ci.yml`

CI با Push شاخه، Pull Request، Push تگ نسخه‌دار، اجرای دستی و زمان‌بندی هفتگی اجرا می‌شود و چهار Job دارد:

۱. `workflow-lint` — بررسی ساختار و Expressionهای Workflow با actionlint.

۲. `validate-powershell-51` — اجرای تست‌ها در ویندوز با مقدار ثابت `shell: powershell`.

۳. `validate-powershell-7` — اجرای تست‌ها در ویندوز با مقدار ثابت `shell: pwsh`.

۴. `package-smoke-test` — پس از موفقیت سه Job قبلی، ساخت ZIP، بررسی SHA-256، استخراج بسته و اجرای تست داخل آن.

دو Job پاورشل عمداً جدا هستند. از `${{ matrix.shell }}` در ویژگی `shell` مراحل استفاده نکن؛ Context مربوط به `matrix` در این ویژگی معتبر نیست. فایل `scripts/Test-WorkflowConfig.ps1` از بازگشت این اشتباه جلوگیری می‌کند.

### Release — `.github/workflows/release.yml`

روش‌های اجرا:

- Push تگ نسخه مانند `v8.0.0` (روش پیشنهادی).
- Actions → Release → Run workflow و وارد کردن تگ موجود؛ امکان ساخت Draft نیز وجود دارد.
- انتشار دستی Release از رابط GitHub که مسیر بازیابی `release.published` را فعال می‌کند.

پیش از انتشار، نسخهٔ Semantic، Commit تگ، `VERSION.txt`، مقدار `$script:AppVersion` و بخش مربوط در `CHANGELOG.md` بررسی می‌شوند. سپس تست‌های Windows PowerShell 5.1 اجرا، ZIP ساخته و SHA-256 آن بررسی می‌شود. مجوز محتوا در سطح Workflow فقط خواندنی است و تنها Job انتشار مجوز `contents: write` می‌گیرد.

### آماده‌سازی نسخهٔ جدید

این سه محل باید هم‌زمان به‌روزرسانی شوند:

۱. `VERSION.txt`
۲. مقدار `$script:AppVersion` در `OmniRoute-ClaudeCode-Manager.ps1`
۳. بخش نسخهٔ جاری در `CHANGELOG.md`

تست محلی در Windows PowerShell 5.1:

```powershell
.\Test-Manager.ps1
.\scripts\Test-WorkflowConfig.ps1
```

سپس Commit و Push و بعد تگ نسخه را Push کن:

```powershell
git add .
git commit -m "release: v8.0.0"
git push origin main

git tag -a v8.0.0 -m "OmniRoute + Claude Code Manager v8.0.0"
git push origin v8.0.0
```

Workflow انتشار از `GITHUB_TOKEN` خود GitHub استفاده می‌کند و نیازی به PAT یا Secret سفارشی ندارد. راهنمای [GITHUB-ACTIONS.md](GITHUB-ACTIONS.md) سناریوهای بازیابی را توضیح می‌دهد.

## عیب‌یابی

برای بررسی مسیر اجرایی Claude:

```powershell
Get-Command claude -All | Format-Table CommandType,Name,Source -AutoSize
where.exe claude
winget list --id Anthropic.ClaudeCode --exact
```

برای آزمایش سرور دانلود:

```powershell
Test-NetConnection downloads.claude.ai -Port 443
curl.exe -I --max-time 20 https://downloads.claude.ai/claude-code-releases/latest
```

برای Proxy، پورت واقعی HTTP یا Mixed را وارد کن؛ پورت SOCKS را بدون اطمینان به‌عنوان HTTP استفاده نکن:

```powershell
$env:HTTPS_PROXY = 'http://127.0.0.1:PORT'
$env:HTTP_PROXY = $env:HTTPS_PROXY
```

## مشارکت، امنیت و مجوز

گزارش باگ و Pull Requestهای محدود و قابل بازتولید خوش‌آمد هستند. قبل از مشارکت `CONTRIBUTING.md` و `SECURITY.md` را بخوان. بکاپ یا لاگ بدون حذف اطلاعات حساس ارسال نکن.

پروژه تحت مجوز [MIT](LICENSE) منتشر می‌شود. این ابزار مستقل و غیررسمی است و وابستگی یا تأیید رسمی از Anthropic، Microsoft یا توسعه‌دهندگان OmniRoute ندارد.
