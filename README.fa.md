<div dir="rtl">

# مدیر OmniRoute و Claude Code CLI

[English documentation](README.md)

**ابزار مدیریت ویندوزی مبتنی بر PowerShell برای نصب، نگهداری، مانیتورینگ، عیب‌یابی و بکاپ‌گیری از OmniRoute و Claude Code CLI**

[دریافت آخرین نسخه](https://github.com/mehrdadmb2/omniroute-claude-code-manager/releases/latest) · [گزارش باگ](https://github.com/mehrdadmb2/omniroute-claude-code-manager/issues) · [تاریخچه تغییرات](CHANGELOG.md)

</div>

---

## معرفی

این پروژه یک ابزار مستقل و غیررسمی برای مدیریت OmniRoute و Claude Code CLI در ویندوز است که با Windows PowerShell 5.1 ساخته شده است. هدف آن فراهم‌کردن یک محیط یکپارچه برای نصب، به‌روزرسانی، بررسی نسخه‌ها، تشخیص مشکلات شبکه و محافظت از داده‌های کاربر است.

**نسخهٔ فعلی: `8.0.0`**

## قابلیت‌ها

- **مانیتورینگ زنده:** نمایش نسخه و وضعیت Claude Code، OmniRoute، Node.js، npm، WinGet، Git for Windows، PowerShell و API محلی OmniRoute.
- **نصب WinGet-first:** استفاده از WinGet به‌عنوان روش اصلی نصب Claude Code، همراه با تلاش مجدد برای خطاهای موقت.
- **حفظ کانال نصب:** به‌روزرسانی Native، WinGet یا npm از همان کانال قبلی تا حد امکان و جلوگیری از ایجاد نصب تکراری.
- **روش‌های جایگزین معتبر:** دانلود باینری رسمی با بررسی SHA-256، نصب‌کننده‌های رسمی و npm به‌عنوان آخرین راه‌حل.
- **مدیریت جداگانهٔ مؤلفه‌ها:** نصب، به‌روزرسانی، نصب مجدد و حذف جداگانهٔ ابزارهای پشتیبانی‌شده.
- **بکاپ و ریستور امن‌تر:** Manifest، شمارش فایل‌ها، بررسی SHA-256، بکاپ ایمنی قبل از ریستور و تلاش برای بازگردانی در صورت شکست.
- **عیب‌یابی شبکه:** بررسی DNS و HTTPS سرویس‌های اصلی و ساخت گزارش JSON.
- **نصب یک‌کلیکی امن:** نصب بدون پرسش‌های تعاملی با حفظ اطلاعات کاربر و بدون اجرای سناریوی حذف کامل.
- **لاگ و گزارش ساختاریافته:** ذخیرهٔ لاگ اجرا و گزارش JSON برای بررسی خطاها.

## نصب و اجرا

۱. وارد صفحهٔ [آخرین Release](https://github.com/mehrdadmb2/omniroute-claude-code-manager/releases/latest) شو.

۲. فایل ZIP نسخهٔ موردنظر را دانلود و در یک پوشه استخراج کن.

۳. فایل `Run-Manager.cmd` را اجرا کن تا منوی اصلی و مانیتورینگ باز شود.

۴. با کلید `R` پنل مانیتورینگ را تازه‌سازی کن.

برای نصب امن و بدون پرسش از `OneClick-Install.cmd` استفاده کن. برای منوی کامل نیز `Advanced-Manager.cmd` در دسترس است.

## رنگ‌های مانیتورینگ

| رنگ | مفهوم |
|---|---|
| سبز | نصب‌شده، آماده یا سازگار |
| زرد | هشدار، نیازمند بررسی یا ابزار اختیاری |
| قرمز | نصب‌نشده، ناسازگار یا غیرقابل‌اجرا |
| خاکستری | ابزار اختیاری که نصب نشده است |

نسخه‌های پنل از سیستم محلی تشخیص داده می‌شوند؛ این پنل به‌تنهایی تضمین نمی‌کند که نسخهٔ نصب‌شده آخرین نسخهٔ اینترنتی است.

## پیش‌نیازها

- ویندوز با Windows PowerShell نسخهٔ 5.1 یا بالاتر.
- اینترنت برای دانلود، نصب و بررسی نسخه‌ها.
- WinGet روش اصلی نصب Claude Code در این ابزار است؛ در صورت نبودن یا شکست آن، مسیرهای جایگزین بررسی می‌شوند.
- Node.js و npm برای مسیر نصب npm برنامهٔ OmniRoute لازم هستند؛ نصب Native یا WinGet کلاد کد به Node.js سیستم نیاز ندارد.
- Git for Windows اختیاری اما برای استفاده از Bash در Claude Code توصیه می‌شود.

## نصب دستی Claude Code

روش Native رسمی در PowerShell:

```powershell
irm https://claude.ai/install.ps1 | iex
```

سپس پنجرهٔ PowerShell را ببند و دوباره باز کن:

```powershell
claude --version
claude doctor
```

روش جایگزین WinGet:

```powershell
winget install Anthropic.ClaudeCode
```

برای به‌روزرسانی نصب WinGet:

```powershell
winget upgrade Anthropic.ClaudeCode
```

از نصب هم‌زمان Native و WinGet خودداری کن، مگر اینکه ترتیب PATH و چند مسیر اجرایی را مدیریت کنی.

## بکاپ و امنیت داده‌ها

پوشه‌های تنظیمات و دادهٔ کاربر ممکن است شامل API Key، توکن ورود، اطلاعات احراز هویت، تاریخچهٔ مکالمات و داده‌های خصوصی باشند. بکاپ‌ها رمزنگاری‌شده نیستند؛ آن‌ها را در محل خصوصی و رمزنگاری‌شده نگهداری کن و هرگز به ریپوی عمومی GitHub ارسال نکن.

## لاگ‌ها و گزارش‌ها

اطلاعات برنامه در مسیر زیر ذخیره می‌شوند:

```text
%USERPROFILE%\OmniRoute-ClaudeCode-Manager\
```

پوشه‌های `Logs`، `Reports`، `Temp` و `Backups` به‌ترتیب برای لاگ اجرا، گزارش JSON، فایل‌های موقت و نسخه‌های پشتیبان استفاده می‌شوند. پیش از ارسال گزارش، نام کاربری، مسیرهای خصوصی، اطلاعات سرویس‌دهنده و توکن‌ها را حذف یا مخفی کن.

[راهنمای کامل سناریوها و بازیابی GitHub Actions](GITHUB-ACTIONS.md)

## GitHub Actions، تست و انتشار خودکار

مخزن دو Workflow مستقل دارد:

### CI — تست و اعتبارسنجی (`.github/workflows/ci.yml`)

این Workflow در همهٔ این حالت‌ها اجرا می‌شود: Push هر شاخه، Pull Request، Push تگ نسخه‌دار، اجرای دستی از تب Actions و اجرای زمان‌بندی‌شدهٔ هفتگی. مراحل آن:

- بررسی ساختار و Expressionهای فایل‌های GitHub Actions با `actionlint`.
- بررسی Syntax تمام فایل‌های PowerShell در Windows PowerShell 5.1 و PowerShell 7.
- اجرای `Test-Manager.ps1` در هر دو نسخهٔ PowerShell.
- ساخت آزمایشی ZIP بدون انتشار، استخراج ZIP، اجرای تست داخل بسته و تطبیق SHA-256.
- بارگذاری خروجی آزمایشی به‌عنوان Artifact با مهلت نگهداری ۱۴ روز.

### Release — انتشار نسخه (`.github/workflows/release.yml`)

سه مسیر انتشار پشتیبانی می‌شود:

۱. **روش پیشنهادی — Push تگ نسخه:** تگی مطابق `VERSION.txt` بساز و Push کن.

۲. **اجرای دستی برای بازیابی:** از تب Actions، Workflow با نام Release را انتخاب کن، روی Run workflow بزن و تگ موجودی مثل `v8.0.0` را وارد کن. این روش برای تکرار انتشار ناموفق، بدون ساخت تگ جدید است. می‌توانی انتشار را به‌صورت Draft نگه داری.

۳. **ساخت Release از رابط GitHub:** اگر Release را از صفحهٔ GitHub ایجاد و Publish کنی، رویداد `release.published` هم بسته و Checksum را تولید و به همان Release اضافه می‌کند. در مخزن‌هایی که Immutable Releases فعال دارند، روش اول را استفاده کن تا فایل‌ها قبل از انتشار نهایی آماده شوند.

قبل از انتشار، اکشن تگ Semantic Version، Commit متناظر با تگ، تطابق مقدار `VERSION.txt` با تنها اعلان `$script:AppVersion` و وجود بخش نسخه در `CHANGELOG.md` را بررسی می‌کند. سپس تست‌های Windows PowerShell 5.1 اجرا می‌شوند، ZIP نسخه‌دار ساخته و SHA-256 آن بررسی می‌شود. در نهایت ZIP، فایل `SHA256SUMS.txt` و توضیحات تغییرات در Release قرار می‌گیرند. تگ‌های پیش‌انتشار مانند `v8.1.0-rc.1` به‌صورت خودکار Pre-release شناخته می‌شوند. اجرای مجدد Workflow همان تگ، فایل‌های هم‌نام را جایگزین می‌کند.

### آماده‌سازی نسخهٔ جدید

این سه محل باید با هم هماهنگ باشند:

۱. فایل `VERSION.txt`
۲. مقدار `$script:AppVersion` در فایل `OmniRoute-ClaudeCode-Manager.ps1`
۳. بخش نسخهٔ جدید در ابتدای `CHANGELOG.md`

قبل از ساخت تگ، در Windows PowerShell 5.1 تست محلی را اجرا کن:

```powershell
.\Test-Manager.ps1
```

سپس Commit و Push کن و در پایان تگ نسخه را Push کن:

```powershell
git add .
git commit -m "release: v8.0.0"
git push origin main

git tag -a v8.0.0 -m "OmniRoute + Claude Code Manager v8.0.0"
git push origin v8.0.0
```

Workflow انتشار از `GITHUB_TOKEN` خود GitHub با دسترسی محدود `contents: write` استفاده می‌کند؛ نیازی به PAT یا Secret سفارشی نیست.

## محدودیت‌ها

تست ایستا جایگزین تست نصب واقعی نیست. عملکرد نصب به وضعیت ویندوز، شبکه، Proxy، WinGet و سرویس‌های خارجی وابسته است. موفقیت یک روش در یک سیستم تضمین نمی‌کند تمام روش‌ها در همهٔ سیستم‌ها موفق باشند.

## مجوز و عدم وابستگی رسمی

این پروژه تحت مجوز MIT منتشر می‌شود. این ابزار مستقل و غیررسمی است و وابستگی یا تأیید رسمی از طرف Anthropic، Microsoft یا توسعه‌دهندگان OmniRoute ندارد.
