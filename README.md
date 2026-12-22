# AnyDesk Unattended Setup (Windows / Hyper-V VM)

Enoklikni (*one-click*) namestitveni komplet za **Windows 10/11** in **Windows Server (vključno s Hyper-V VM-ji)**, ki z enim zagonom pripravi zanesljiv oddaljen dostop prek **AnyDeska** iz zunanjega omrežja — tudi brez odprte lokalne seje, po zaprtju RDP okna, po ponovnem zagonu in v ločljivosti **16:9 (`1920×1080`)**.

---

## Kaj je to in zakaj obstaja

Na virtualnih računalnikih (npr. Hyper-V) in brezzaslonskih (*headless*) strežnikih se pri oddaljenem dostopu pogosto pojavijo štiri težave:
1. ob zaprtju RDP seje s križcem (`X`) se uporabniška seja zaklene/odklopi in AnyDesk ne vidi več odprtih oken,
2. po ponovnem zagonu se uporabniška seja ne odpre sama, dokler se nekdo ročno ne prijavi,
3. če `AnyDesk --control` ni v zagonskem ključu `Run`, lahko samodejno ponovno povezovanje takoj po restartu zadene `IPC timeout` (črn zaslon),
4. osnovni konzolni zaslon v Hyper-V je pogosto zaklenjen na `1024×768` (`4:3`) namesto `1920×1080` (`16:9`).

Skripta **[`Setup-AnyDesk-Unattended.cmd`](Setup-AnyDesk-Unattended.cmd)** vse to uredi samodejno in ponovljivo na več računalnikih.

---

## Kaj naredi skripta (7 korakov)

Ob dvokliku se sama dvigne z **UAC (Administrator)** in izvede:

1. **Namestitev AnyDeska (`1/7`):** Če AnyDesk še ni nameščen, prenese uradni namestitveni program (`download.anydesk.com/AnyDesk.exe`) in ga tiho namesti kot Windows storitev.
2. **Storitev in avto-zagon (`2/7`):** Nastavi storitev **`AnyDesk`** na **`Automatic`** z avtomatskim ponovnim zagonom ob napaki (`5s / 5s / 10s`) ter doda **`AnyDesk.exe --control`** v `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run`.
3. **Napajanje zaslona (`3/7`):** Nastavi izklop zaslona (`VIDEOIDLE`) na **`0` (Nikoli)** na aktivni napajalni shemi.
4. **Samodejna konzola ob zaprtju RDP (`4/7`):** Ustvari zaščiteno skripto `C:\ProgramData\AutoConsoleOnRdpClose\keep-console.ps1` in sistemsko opravilo **`AutoConsoleOnRdpDisconnect`** (`NT AUTHORITY\SYSTEM`, sprožilec `RemoteDisconnect` z zamikom `1 s`), ki odklopljeno RDP sejo prek Win32 API (`WTSEnumerateSessions`) in `tscon.exe <ID> /dest:console` samodejno prenese na konzolo.
5. **Navidezni zaslon 16:9 (`5/7`):** Prenese in namesti Microsoft WHQL-podpisan gonilnik **`usbmmidd_v2`** (`USB Mobile Monitor Virtual Display`), nastavi `1920×1080` (`16:9`) ter registrira opravili **`EnableVirtual16x9Display`** (`AtStartup`) in **`SwitchToVirtual16x9OnLogon`** (`AtLogOn`, ki na konzoli samodejno preklopi na *Show only on 2*). *(Izpustljivo z `--skip-vdd`.)*
6. **AnyDesk Unattended Access (`6/7`):** Skrito vpraša za trajno geslo za nenadzorovan dostop in ga nastavi prek `AnyDesk.exe --set-password` *(Enter = preskok)*.
7. **Windows AutoLogon ob restartu (`7/7`):** Po želji z uradnim Microsoftovim orodjem **`Autologon64.exe`** (`live.sysinternals.com/Autologon64.exe`) nastavi šifrirano samodejno prijavo v Windows LSA *(Enter = preskok)*.

Na koncu izpiše ime računalnika in njegov **AnyDesk ID**.

---

## Hitra uporaba

```bat
:: Interaktivni zagon (dvoklik ali CMD)
Setup-AnyDesk-Unattended.cmd

:: Popolnoma tih zagon brez vprašanj (npr. na fizičnem PC-ju brez navideznega zaslona)
Setup-AnyDesk-Unattended.cmd --nopause --skip-password --skip-autologon --skip-vdd
```

### Stikala ukazne vrstice
| Stikalo | Opis |
| --- | --- |
| `--nopause` | Ne čaka na pritisk tipke ob zaključku |
| `--skip-password` | Preskoči nastavitev gesla za AnyDesk Unattended Access |
| `--skip-autologon` | Preskoči nastavitev Windows AutoLogon |
| `--skip-vdd` | Preskoči namestitev navideznega zaslona `1920×1080` |

---

## Datoteke v repozitoriju

- [`Setup-AnyDesk-Unattended.cmd`](Setup-AnyDesk-Unattended.cmd) — glavna *one-click* hibridna batch + PowerShell skripta
- [`NAVODILA.md`](NAVODILA.md) — podrobna navodila za nastavitev, varnost (2FA, ACL) in preverjanje delovanja
- [`.gitignore`](.gitignore) — izključi prenesene `.exe` / `.zip` / `.log` datoteke
- [`LICENSE`](LICENSE) — MIT licenca

---

## Varnostne opombe

- **AutoLogon:** Če ga vklopiš, bo namizje po ponovnem zagonu samodejno odklenjeno za vsakogar z dostopom do fizičnega monitorja ali Hyper-V konzole gostitelja. Kadarkoli ga lahko izklopiš z `Autologon64.exe` → **Disable**.
- **AnyDesk varnost:** Priporočljivo je vklopiti **2FA** in **Access Control List (ACL)** pod *AnyDesk → Settings → Access*, da se lahko povežejo samo tvoji zaupanja vredni AnyDesk ID-ji.
- **Zunanje komponente:** Skripta po potrebi prenese uradne pakete neposredno od založnikov ([AnyDesk](https://download.anydesk.com/AnyDesk.exe), [Amyuni `usbmmidd_v2`](https://www.amyuni.com/downloads/usbmmidd_v2.zip), [Microsoft Sysinternals `Autologon64`](https://live.sysinternals.com/Autologon64.exe)).
