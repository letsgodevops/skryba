<img src="Assets/Skryba.png" width="104" alt="Logo Skryby">

# Skryba

**Polski** · [English](README.en.md)

Aplikacja na pasek menu macOS do lokalnej transkrypcji rozmów po polsku, angielsku i niemiecku. Wykorzystuje ScreenCaptureKit, TinyASR i TinyLID. Po instalacji działa offline.

[Pobierz najnowszą wersję](https://github.com/letsgodevops/skryba/releases/latest) · Apple Silicon · macOS 15 lub nowszy

![Transkrypcja rozmowy ze Slacka i tłumaczenie z angielskiego i niemieckiego na polski](Assets/translation.png)

*Zrzut przedstawia fikcyjną rozmowę.*

## Instalacja

1. Na Macu z Apple Silicon i macOS 15 lub nowszym pobierz ZIP oraz `SHA256SUMS.txt` z [najnowszego wydania](https://github.com/letsgodevops/skryba/releases/latest).
2. W katalogu pobierania uruchom `shasum -a 256 -c SHA256SUMS.txt`. Sprawdź, czy wynik to `OK`.
3. Rozpakuj ZIP, przenieś `Skryba.app` do folderu Aplikacje i otwórz. Jeśli masz wcześniejszą wersję, najpierw zakończ transkrypcję i zamknij aplikację.

Paczka ma podpis ad hoc, bez certyfikatu Apple Developer ID i notaryzacji. macOS może zablokować pierwsze uruchomienie. Na zarządzanym Macu obowiązują zasady organizacji.

## Obsługa

![Wybór źródła, języka, mikrofonu i tłumaczenia](Assets/setup.png)

Ustawienia zmienisz w oknie transkrypcji lub pod ikoną ucha na pasku menu. Wybierz Zoom, Slack, Chrome, Safari, Zen lub cały dźwięk Maca. Wybierz język albo tryb automatyczny, ustaw mikrofon i kliknij **Start**. Przy pierwszym uruchomieniu zezwól na dostęp do dźwięku systemowego i nagrywania ekranu oraz, jeśli używasz mikrofonu, na dostęp do mikrofonu.

- **Tłumacz na żywo** włącz w oknie lub pod ikoną ucha. Domyślny cel to polski. W oknie możesz też wybrać angielski lub niemiecki. Przed spotkaniem wybierz **Pakiety** i przygotuj potrzebne pary Apple Translation. Otwarty panel sam sprawdza gotowość pakietów. Postęp pobierania pokazuje macOS w **Translation Languages**. Pierwsze pobranie wymaga internetu i zgody w macOS. Tłumaczenie działa na urządzeniu. Gdy brakuje pakietu, Skryba proponuje pobranie raz dla danej pary w sesji. Po wybraniu **Pobierz** i instalacji ponawia tłumaczenie pierwszej wypowiedzi. Po wybraniu **Nie teraz** możesz wrócić do menu **Pakiety**. Pozostałe języki nadal działają. Jeśli pobieranie się nie rozpoczyna, sprawdź języki tłumaczenia w Ustawieniach systemowych › Ogólne › Język i region.
- Skryba tłumaczy kolejne rozpoznane wypowiedzi po pauzie. Pomija język docelowy. Zmiana celu lub wyłączenie tłumaczenia anuluje oczekujące tłumaczenia. Oryginał zapisuje się niezależnie. Po **Stop** poczekaj na zakończenie tłumaczenia i wybierz **Zapisz kopię**, aby zachować obie wersje w osobnym pliku historii przed kolejną sesją.
- **Auto-scroll** przewija podgląd do najnowszej wypowiedzi. Przewinięcie w górę wyłącza tę opcję. Włącz ją ponownie, aby wrócić do bieżącego tekstu.
- Uzyskaj zgodę uczestników. Przeglądarka udostępnia dźwięk wszystkich kart. Tryb systemowy obejmuje także inne rozmowy i powiadomienia.
- **Dołącz mój mikrofon** możesz przełączać także podczas transkrypcji w obu miejscach. Skryba zapisze końcówkę wypowiedzi i będzie dalej zapisywać dźwięk aplikacji w tym samym pliku. Źródło i język można zmienić po zatrzymaniu sesji.
- Mikrofon działa niezależnie od wyciszenia w aplikacji spotkania. Zamknięcie podglądu nie zatrzymuje sesji. Wybierz **Stop**.
- Skryba rozdziela głos z mikrofonu i dźwięk aplikacji. Nie identyfikuje poszczególnych uczestników. Zmiana języka w środku wypowiedzi może obniżyć dokładność.
- Pliki Markdown trafiają do systemowego folderu Dokumenty, do `~/Documents/skryba`. Przy uruchomieniu Skryba przenosi poprzedni folder `~/skryba`, jeśli zawiera wyłącznie zapisy Markdown i folder docelowy jeszcze nie istnieje. Jeśli synchronizujesz Dokumenty z iCloud, synchronizacja obejmie także transkrypcje. Aplikacja nie zapisuje audio ani obrazu. Historia umożliwia wyszukiwanie w nazwach i treści wszystkich lub zaznaczonych rozmów, zmianę nazw i przenoszenie plików do Kosza.

## Budowanie ze źródeł

Potrzebujesz Apple Silicon, narzędzi Xcode Command Line Tools z SDK macOS 15 lub nowszym oraz stabilnego Rust z Cargo obsługującego edycję 2024. Testy korzystają z głosów systemowych Zosia, Samantha i Anna.

```sh
./setup.sh
./build.sh
./test.sh
open build/Skryba.app
```

Skrypt przygotowawczy pobiera wskazaną wersję silnika i pięć potrzebnych modeli z GitHub. Kompilacja działa offline. Testy używają syntetycznej mowy i plików tymczasowych. Nie wymagają spotkania ani dostępu do mikrofonu.

## Paczka wydania

Po kompilacji i testach wykonaj w katalogu repozytorium poniższe polecenia.

```sh
cd build
version=$(plutil -extract CFBundleShortVersionString raw Skryba.app/Contents/Info.plist)
archive="Skryba-$version-macOS-arm64.zip"
ditto -c -k --keepParent --norsrc Skryba.app "$archive"
shasum -a 256 "$archive" > SHA256SUMS.txt
```

## Współpraca

[Jak zgłaszać zmiany](CONTRIBUTING.md) · [Prywatne zgłaszanie luk](SECURITY.md)

## Licencja

Kod Skryby jest dostępny na [licencji MIT](LICENSE). Copyright © 2026 LetsGoDevOps.

[Licencje i źródła komponentów zewnętrznych](THIRD_PARTY.md)
