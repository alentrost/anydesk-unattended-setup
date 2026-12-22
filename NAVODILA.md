# Navodila: AnyDesk (Unattended Access) + samodejna konzola + 16:9 + AutoLogon

Ta komplet je namenjen hitri nastavitvi več Windows računalnikov ali virtualnih strežnikov (VM) za zanesljiv oddaljen dostop iz zunanjega omrežja — **tudi če lokalna seja ni odprta**, **po zaprtju RDP okna**, **po ponovnem zagonu** in v **16:9 (`1920×1080`)** ločljivosti.

---

## 1. Nastavitev z enim klikom (na vsakem računalniku)

1. Kopiraj datoteko **`Setup-AnyDesk-Unattended.cmd`** na ciljni računalnik (ali jo zaženi s skupne mreže / USB ključa).
   - **Opomba za `Autologon64.exe`:** Če ima ciljni računalnik internet, ti **ni treba** kopirati `Autologon64.exe` zraven — skripta ga po potrebi sama začasno prenese z uradnega Microsoftovega strežnika (`live.sysinternals.com`). Če je brez interneta, kopiraj obe datoteki v isto mapo.
2. Dvoklikni **`Setup-AnyDesk-Unattended.cmd`** (in potrdi **UAC / Da**, če se prikaže).
3. Skripta samodejno izvede 7 korakov:
   1. **AnyDesk (`1/7`):** Če še ni nameščen, prenese uradni `AnyDesk.exe` (`download.anydesk.com/AnyDesk.exe`) in ga tiho namesti kot Windows storitev.
   2. **Storitev in avto-zagon (`2/7`):** Nastavi storitev **`AnyDesk`** na **`Automatic`** s samodejnim ponovnim zagonom ob napaki (`5s / 5s / 10s`) ter doda **`AnyDesk.exe --control`** v Windows **`Run`** (`HKLM\...\Run`), da je uporabniški proces pripravljen takoj po prijavi (prepreči črni zaslon / `IPC timeout` ob ponovni povezavi po restartu).
   3. **Napajanje zaslona (`3/7`):** Izklopi samodejni izklop zaslona (`VIDEOIDLE = 0`), da VM ali brezzaslonski računalniki ne potemnijo.
   4. **Samodejna konzola ob zaprtju RDP (`4/7`):** Ustvari skripto `C:\ProgramData\AutoConsoleOnRdpClose\keep-console.ps1` in opravilo **`AutoConsoleOnRdpDisconnect`** (pod `SYSTEM`), ki ob vsakem zaprtju RDP okna (`X`) po `1 s` samodejno prenese sejo na konzolo (`tscon <ID> /dest:console`), zato vsa odprta okna ostanejo vidna v AnyDesku.
   5. **Navidezni zaslon 16:9 (`5/7`):** Namesti Microsoft WHQL-podpisan gonilnik **`usbmmidd_v2`** (`USB Mobile Monitor Virtual Display`) na **`1920×1080` (`16:9`)**, zagonsko opravilo **`EnableVirtual16x9Display`** ter prijavno opravilo **`SwitchToVirtual16x9OnLogon`** (ki ob prijavi na konzoli samodejno preklopi na *Show only on 2*, če je osnovni Hyper-V `1024×768` zaslon še priklopljen). *Na fizičnem PC-ju z 16:9 monitorjem lahko ta korak preskočiš z `--skip-vdd`.*
   6. **AnyDesk Unattended Access (`6/7`):** Skrito vpraša za geslo za **Unattended Access** (pritisni **Enter**, če ga želiš nastaviti ročno v GUI).
   7. **AutoLogon ob restartu (`7/7`):** Po želji vklopi samodejno Windows prijavo ob zagonu z uradnim orodjem **`Autologon64.exe`** (geslo šifrira v Windows LSA; domene ti ni treba vpisovati, ker skripta sama uporabi `$env:USERDOMAIN`). Pritisni **Enter**, če AutoLogona ne želiš.
4. Na koncu skripta izpiše ime računalnika in njegov **AnyDesk ID**.

*(Za povsem tiho izvedbo brez vprašanj in brez čakanja uporabi stikala: `Setup-AnyDesk-Unattended.cmd --nopause --skip-password --skip-autologon`, po želji še `--skip-vdd`.)*

> [!WARNING]
> Če vklopiš **AutoLogon**, se Windows po ponovnem zagonu samodejno prijavi v odklenjeno namizno sejo (dostopno vsakomur z dostopom do fizičnega monitorja ali Hyper-V konzole). Za izklop kadarkoli zaženi `Autologon64.exe` in klikni **Disable**. Če orodje odpiraš ročno na računalniku brez AD domene (`WORKGROUP`), pusti polje **Domain** prazno, vpiši `.` ali ime računalnika.

---

## 2. Ročna nastavitev ali dodatna zaščita Unattended Access v AnyDesku

Če si geslo v skripti preskočil ali želiš dodatno varnost:

1. Odpri **AnyDesk** → meni **`≡`** (zgoraj desno) → **Settings** → **Access**.
2. V razdelku **Interactive Access** po želji izberi *Always show incoming session requests* ali *Never show incoming session requests* (če želiš povsem tihi dostop samo z geslom).
3. V razdelku **Unattended Access**:
   - Klikni **Set password**, izberi profil **Unattended Access**, vnesi močno geslo in klikni **Apply**.
   - Po želji vklopi **Enable Two-factor Authentication (2FA)**.
4. *(Priporočeno za strežnike)* V razdelku **Access Control List (ACL)**:
   - Vklopi **Restrict client access to the following AnyDesk addresses** in dodaj samo AnyDesk ID-je tvojih naprav (prenosnik, telefon).

---

## 3. Kako se obnaša v praksi

- **Ko zapreš RDP okno s križcem (`X`):**
  Po ~1 sekundi se seja sama prenese na konzolo (`console`). V AnyDesku nato vidiš natanko tista odprta okna, ki si jih pustil v RDP seji.
- **Ko ponovno zaženeš računalnik / VM (`Restart`):**
  - **Z vklopljenim AutoLogonom:** Windows se sam prijavi na konzolo, zažene `AnyDesk --control`, vklopi `1920×1080` zaslon in takoj omogoči dostop do namizja.
  - **Brez AutoLogona:** Storitev `AnyDesk` se zažene že pred prijavo; ob povezavi vidiš Windows prijavni zaslon (za vpis klikni `Ctrl+Alt+Del` v AnyDesku).
  - **Če po kliku *Restart* znotraj AnyDeska samodejni zavihek ostane črn:** Samodejno ponovno povezovanje včasih prehiti zagon Windowsov — samo zapri tisti zavihek (`×`) in ponovno klikni na ID naprave.
- **Če je zaslon v AnyDesku še vedno 4:3 (`1024×768`):**
  - Če si skripto zagnal prek RDP, se samodejni preklop na **Show only on 2 (`1920×1080`)** izvede ob prvi prijavi na konzolo (`SwitchToVirtual16x9OnLogon`).
  - Ročno ga lahko preklopiš tudi kadarkoli: v zgornji vrstici AnyDeska izberi zaslon **`2`** ali pritisni **`Win + P`** → **Second screen only**.
- **Omrežje z blokiranim UDP (kot na tem VM-ju):**
  AnyDesk samodejno uporabi **TCP `443` / `80`** za povezavo navzven — na usmerjevalniku ne potrebuješ nobenega *port-forwardinga*.
- **Omejitev brezplačne licence AnyDesk:**
  Brezplačna različica je namenjena osebni rabi. Pri pogostejši uporabi na strežnikih ali več računalnikih lahko AnyDesk prikaže *Commercial Use Detected* (odštevanje pred povezavo) ali prekine sejo po ~60 min (lahko se takoj povežeš nazaj).

---

## 4. Hitro preverjanje na novem računalniku

1. Odpri **AnyDesk** in preveri, da je zgoraj levo **zelena kljukica** (povezava pripravljena).
2. V **Services (`services.msc`)** preveri, da storitev **`AnyDesk`** teče (`Running`, `Automatic`).
3. V **Task Manager → Startup** (ali `HKLM\...\Run`) preveri, da je vpisan **`AnyDesk`** (`--control`).
4. V **Task Scheduler (`taskschd.msc`)** preveri, da so opravila v stanju `Ready`:
   - `AutoConsoleOnRdpDisconnect`
   - `EnableVirtual16x9Display` *(razen če je bil uporabljen `--skip-vdd`)*
   - `SwitchToVirtual16x9OnLogon` *(razen če je bil uporabljen `--skip-vdd`)*
5. Odklopi se z lokalnega omrežja (npr. prek mobilne točke na telefonu) in preizkusi povezavo na izpisani AnyDesk ID z geslom za Unattended Access.
