# SPDX-License-Identifier: GPL-3.0-or-later
extends "res://components/words.gd"
## Launcher wording. Columns as in the base table: zh_CN, en, fr, de, ja, ko, ru, es.
const L:={
    "title":["组件","Components","Composants","Komponenten","コンポーネント","구성 요소","Компоненты","Componentes"],
    "import":["导入组件","Import","Importer","Importieren","インポート","가져오기","Импорт","Importar"],
    "all":["全部","All","Tous","Alle","すべて","전체","Все","Todos"],
    "enabled":["启用","Enabled","Activé","Aktiv","有効","사용 중","Включено","Activado"],
    "disabled":["未开启","Off","Désactivé","Inaktiv","無効","꺼짐","Выключено","Desactivado"],
    "missing":["未安装","Not installed","Non installé","Fehlt","未導入","미설치","Нет","No instalado"],
    "name":["名称","Name","Nom","Name","名称","이름","Название","Nombre"],
    "size":["占用","Size","Taille","Größe","サイズ","크기","Размер","Tamaño"],
    "state":["状态","Status","État","Status","状態","상태","Состояние","Estado"],
    "aircraft":["机模","Aircraft","Avions","Flugzeuge","機体","기체","Самолёты","Aviones"],
    "landscape":["地景","Landscapes","Paysages","Landschaften","地景","지형","Ландшафты","Paisajes"],
    "one_aircraft":["机模","Aircraft","Avion","Flugzeug","機体","기체","Самолёт","Avión"],
    "one_landscape":["地景","Landscape","Paysage","Landschaft","地景","지형","Ландшафт","Paisaje"],
    "pilot":["可驾驶","Pilot seat","Pilotable","Pilotenplatz","操縦可","조종 가능","Есть кабина","Pilotable"],
    "ai":["仅 AI","AI only","IA seule","Nur KI","AI 専用","AI 전용","Только ИИ","Solo IA"],
    "group_aircraft":["{0} 架启用，其中 {1} 架可驾驶","{0} enabled, {1} with a pilot seat","{0} activés, dont {1} pilotables","{0} aktiv, davon {1} mit Pilotenplatz","有効 {0}、うち操縦可 {1}","{0}대 사용 중, 조종 가능 {1}대","Включено {0}, с кабиной {1}","{0} activados, {1} pilotables"],
    "group_landscape":["{0} 个启用","{0} enabled","{0} activé(s)","{0} aktiv","有効 {0}","{0}개 사용 중","Включено {0}","{0} activado(s)"],
    "nothing":["没有处于此状态的组件。","No components in this state.","Aucun composant dans cet état.","Keine Komponenten in diesem Zustand.","この状態のコンポーネントはありません。","이 상태의 구성 요소가 없습니다.","Нет компонентов в этом состоянии.","No hay componentes en este estado."],
    "enter":["进入模拟器","Enter simulator","Entrer","Simulator starten","シミュレーターへ","시뮬레이터 시작","Войти в симулятор","Entrar"],
    "ready":["可以进入","Ready","Prêt","Bereit","準備完了","준비됨","Готово","Listo"],
    "ready_counts":["已启用 {0} 个地景和 {1} 架机模，其中 {2} 架可驾驶。","Landscapes {0}, aircraft {1}, with a pilot seat {2}.","Paysages {0}, avions {1}, dont pilotables {2}.","Landschaften {0}, Flugzeuge {1}, mit Pilotenplatz {2}.","地景 {0}、機体 {1}、うち操縦可 {2}。","지형 {0}, 기체 {1}, 조종 가능 {2}.","Ландшафты {0}, самолёты {1}, с кабиной {2}.","Paisajes {0}, aviones {1}, pilotables {2}."],
    "not_ready":["还不能进入","Not ready yet","Pas encore prêt","Noch nicht bereit","まだ開始できません","아직 시작할 수 없음","Пока нельзя войти","Aún no se puede entrar"],
    "version":["版本","Version","Version","Version","バージョン","버전","Версия","Versión"],
    "room":["占用空间","Disk space","Espace disque","Speicherplatz","使用容量","디스크 공간","Место на диске","Espacio en disco"],
    "origin":["来源","Source","Source","Quelle","入手元","출처","Источник","Origen"],
    "core":["程序版本要求","Program version","Version requise","Programmversion","必要な本体版","필요 프로그램 버전","Версия программы","Versión necesaria"],
    "core_from":["{0} 起","{0} or later","{0} ou ultérieure","ab {0}","{0} 以降","{0} 이상","от {0}","{0} o posterior"],
    "core_range":["{0} 至 {1}","{0} to {1}","{0} à {1}","{0} bis {1}","{0} ～ {1}","{0} ~ {1}","от {0} до {1}","de {0} a {1}"],
    "seat":["驾驶","Flown by","Pilotage","Steuerung","操縦","조종","Управление","Pilotaje"],
    "seat_pilot":["玩家或 AI","Player or AI","Joueur ou IA","Spieler oder KI","プレイヤーまたは AI","플레이어 또는 AI","Игрок или ИИ","Jugador o IA"],
    "extent":["范围","Area","Zone","Gebiet","範囲","범위","Область","Área"],
    "airfields":["机场","Airfields","Aérodromes","Flugplätze","飛行場","비행장","Аэродромы","Aeródromos"],
    "bundled":["随程序提供","Included","Inclus","Mitgeliefert","本体に付属","프로그램에 포함","В составе программы","Incluido"],
    "local":["本地包","Local package","Paquet local","Lokales Paket","ローカルパッケージ","로컬 패키지","Локальный пакет","Paquete local"],
    "bundled_note":["随程序提供，可以停用，不能卸载。","Included with the program. It can be switched off but not removed.","Fourni avec le programme. Désactivable, mais non supprimable.","Teil des Programms. Abschaltbar, aber nicht entfernbar.","本体に付属しています。無効にできますが削除はできません。","프로그램에 포함되어 끌 수는 있지만 제거할 수 없습니다.","Поставляется с программой. Можно выключить, но не удалить.","Incluido con el programa. Se puede desactivar, pero no quitar."],
    "music":["启动器音乐","Launcher music","Musique du lanceur","Launcher-Musik","ランチャーの音楽","런처 음악","Музыка лаунчера","Música del lanzador"],
    "music_off":["音乐已关","Music off","Musique coupée","Musik aus","音楽オフ","음악 꺼짐","Музыка выключена","Música apagada"],
    "music_volume":["音量","Volume","Volume","Lautstärke","音量","음량","Громкость","Volumen"],
    "music_random":["随机","Shuffle","Aléatoire","Zufällig","ランダム","무작위","Случайно","Aleatorio"],
    "music_random_note":["从已安装的机体里选，每次启动换一首","A different installed aircraft at every start","Un autre avion installé à chaque démarrage","Bei jedem Start ein anderes installiertes Flugzeug","導入済みの機体から起動ごとに選びます","시작할 때마다 설치된 기체에서 선택","При каждом запуске другой самолёт из установленных","Un avión instalado distinto en cada inicio"],
    "music_none":["已安装的机体都没有主题音乐","No installed aircraft has a theme","Aucun avion installé n’a de thème","Kein installiertes Flugzeug hat ein Titelstück","テーマ曲を持つ機体がありません","테마 음악이 있는 기체가 없습니다","У установленных самолётов нет своей темы","Ningún avión instalado tiene tema"],
    "music_next":["换一首","Next theme","Thème suivant","Nächstes Stück","次の曲","다음 곡","Следующая тема","Siguiente tema"],
    "theme":["主题音乐","Theme","Thème","Titelstück","テーマ曲","테마 음악","Тема","Tema"],
    "theme_use":["设为启动器音乐","Play this in the launcher","Utiliser dans le lanceur","Im Launcher spielen","ランチャーで流す","런처에서 재생","Играть в лаунчере","Usar en el lanzador"],
    "theme_used":["正在用作启动器音乐，再点一次改回随机","Plays in the launcher. Click again for shuffle","Utilisé dans le lanceur. Cliquez pour revenir à l’aléatoire","Spielt im Launcher. Erneut klicken für Zufall","ランチャーで使用中。もう一度押すとランダム","런처에서 재생 중. 다시 누르면 무작위","Играет в лаунчере. Нажмите ещё раз для случайного выбора","Suena en el lanzador. Pulse otra vez para aleatorio"],
    "no_theme":["无","None","Aucun","Keins","なし","없음","Нет","Ninguno"],
    "verify":["校验文件","Check files","Vérifier","Dateien prüfen","ファイル検証","파일 검사","Проверить файлы","Comprobar"],
    "verifying":["正在校验：{0}","Checking: {0}","Vérification : {0}","Prüfung: {0}","検証中：{0}","검사 중: {0}","Проверка: {0}","Comprobando: {0}"],
    "verify_ok":["{0} 个文件都与清单一致。","All {0} files match the manifest.","Les {0} fichiers correspondent au manifeste.","Alle {0} Dateien stimmen mit dem Manifest überein.","{0} 個のファイルはすべて一致しました。","파일 {0}개가 모두 목록과 일치합니다.","Файлов проверено {0}, все совпадают.","Los {0} archivos coinciden con el manifiesto."],
    "verify_bad":["{0} 个文件损坏或缺失，请重新导入。","{0} files are damaged or missing. Import the package again.","{0} fichiers endommagés ou absents. Importez de nouveau.","{0} Dateien beschädigt oder fehlend. Bitte erneut importieren.","{0} 個のファイルが破損または不足しています。再度インポートしてください。","파일 {0}개가 손상되었거나 없습니다. 다시 가져오세요.","Повреждено или нет файлов {0}. Импортируйте снова.","{0} archivos dañados o ausentes. Vuelva a importar."],
    "verify_bad_one":["1 个文件损坏或缺失，请重新导入。","1 file is damaged or missing. Import the package again.","1 fichier endommagé ou absent. Importez de nouveau.","1 Datei beschädigt oder fehlend. Bitte erneut importieren.","1 個のファイルが破損または不足しています。再度インポートしてください。","파일 1개가 손상되었거나 없습니다. 다시 가져오세요.","Повреждён или отсутствует 1 файл. Импортируйте снова.","1 archivo dañado o ausente. Vuelva a importar."],
    "remove":["卸载","Remove","Supprimer","Entfernen","削除","제거","Удалить","Quitar"],
    "remove_title":["卸载 {0}？","Remove {0}?","Supprimer {0} ?","{0} entfernen?","{0} を削除しますか？","{0} 제거?","Удалить {0}?","¿Quitar {0}?"],
    "remove_text":["将删除这个组件的 {0} 个文件，释放 {1}。此操作不能撤销，再次使用需要重新导入组件包。","This deletes the component’s {0} files and frees {1}. It cannot be undone. To use it again, import the package again.","Supprime les {0} fichiers du composant et libère {1}. Irréversible. Il faudra réimporter le paquet.","Löscht die {0} Dateien der Komponente und gibt {1} frei. Nicht umkehrbar. Danach muss das Paket neu importiert werden.","このコンポーネントの {0} ファイルを削除し、{1} を空けます。元に戻せません。再利用には再インポートが必要です。","이 구성 요소의 파일 {0}개를 삭제해 {1}를 확보합니다. 되돌릴 수 없으며 다시 쓰려면 가져와야 합니다.","Будет удалено файлов {0}, освободится {1}. Отменить нельзя. Для использования потребуется новый импорт.","Elimina los {0} archivos del componente y libera {1}. No se puede deshacer. Para usarlo habrá que importarlo de nuevo."],
    "remove_kept":["文件夹里有不属于组件的文件，已移到：{0}","Files that do not belong to the component were moved to {0}","Des fichiers étrangers au composant ont été déplacés vers {0}","Fremde Dateien wurden verschoben nach {0}","コンポーネント以外のファイルを移動しました：{0}","구성 요소가 아닌 파일을 옮겼습니다: {0}","Посторонние файлы перемещены в {0}","Los archivos ajenos se movieron a {0}"],
    "cancel":["取消","Cancel","Annuler","Abbrechen","キャンセル","취소","Отмена","Cancelar"],
    "close":["关闭","Close","Fermer","Schließen","閉じる","닫기","Закрыть","Cerrar"],
    "p_absent":["本机没有这个组件的文件。导入它的组件包后即可启用。","Its files are not on this computer. Import its package to use it.","Ses fichiers sont absents. Importez son paquet pour l’utiliser.","Die Dateien fehlen auf diesem Computer. Bitte das Paket importieren.","ファイルがありません。パッケージをインポートすると使用できます。","이 컴퓨터에 파일이 없습니다. 패키지를 가져오면 사용할 수 있습니다.","Файлов нет на этом компьютере. Импортируйте пакет компонента.","Sus archivos no están en este equipo. Importe su paquete para usarlo."],
    "p_files":["缺少 {0} 个文件，例如 {1}","{0} files are missing, such as {1}","Il manque {0} fichiers, par exemple {1}","{0} Dateien fehlen, zum Beispiel {1}","{0} 個のファイルが不足しています。例：{1}","파일 {0}개가 없습니다. 예: {1}","Не хватает файлов: {0}. Например, {1}","Faltan {0} archivos, por ejemplo {1}"],
    "p_files_one":["缺少 1 个文件：{1}","1 file is missing: {1}","Il manque 1 fichier : {1}","1 Datei fehlt: {1}","1 個のファイルが不足しています：{1}","파일 1개가 없습니다: {1}","Не хватает 1 файла: {1}","Falta 1 archivo: {1}"],
    "p_manifest":["组件清单已损坏，请重新导入组件包。","The component manifest is damaged. Import the package again.","Le manifeste est endommagé. Réimportez le paquet.","Das Manifest ist beschädigt. Bitte das Paket erneut importieren.","マニフェストが破損しています。再度インポートしてください。","목록 파일이 손상되었습니다. 패키지를 다시 가져오세요.","Описание компонента повреждено. Импортируйте пакет снова.","El manifiesto está dañado. Vuelva a importar el paquete."],
    "p_unsafe":["文件里有不允许的内容，已停止使用这个组件。","A file holds content that is not allowed, so this component is not used.","Un fichier contient un élément interdit. Composant non utilisé.","Eine Datei enthält Unzulässiges. Die Komponente wird nicht verwendet.","許可されない内容が含まれるため使用を停止しました。","허용되지 않는 내용이 있어 사용하지 않습니다.","Файл содержит недопустимые данные, компонент не используется.","Un archivo tiene contenido no permitido. El componente no se usa."],
    "p_core":["需要 {0} 或更高版本的程序。","Needs program version {0} or later.","Nécessite la version {0} ou ultérieure.","Benötigt Programmversion {0} oder neuer.","本体 {0} 以降が必要です。","프로그램 {0} 이상이 필요합니다.","Нужна версия программы {0} или новее.","Necesita la versión {0} o posterior."],
    "p_core_max":["只适用于 {0} 及更早版本的程序。","Only works with program version {0} or earlier.","Compatible jusqu’à la version {0}.","Nur bis Programmversion {0} geeignet.","本体 {0} 以前にのみ対応しています。","프로그램 {0} 이하에서만 작동합니다.","Работает только с версией {0} и старше.","Solo funciona con la versión {0} o anterior."],
    "p_profile":["这个版本的程序没有 {0} 的飞行参数。","This program version has no flight data for {0}.","Cette version n’a pas de données de vol pour {0}.","Diese Programmversion hat keine Flugdaten für {0}.","この本体には {0} の飛行データがありません。","이 버전에는 {0} 비행 데이터가 없습니다.","В этой версии нет полётных данных для {0}.","Esta versión no tiene datos de vuelo de {0}."],
    "p_dependency":["它依赖的组件没有启用：{0}","A component it needs is not enabled: {0}","Un composant requis n’est pas activé : {0}","Eine benötigte Komponente ist nicht aktiv: {0}","必要なコンポーネントが無効です：{0}","필요한 구성 요소가 꺼져 있습니다: {0}","Не включён нужный компонент: {0}","Falta activar un componente necesario: {0}"],
    "i_lead":["选择一个组件包（zip），或含有 component.json 的文件夹。分卷的组件包选任意一卷，其余分卷放在同一文件夹。","Choose a component package (zip) or a folder with component.json. For a package in several volumes choose any one and keep the others beside it.","Choisissez un paquet (zip) ou un dossier contenant component.json. Pour un paquet en plusieurs volumes, choisissez-en un et gardez les autres à côté.","Ein Paket (zip) oder einen Ordner mit component.json wählen. Bei mehreren Teilen einen beliebigen wählen, die übrigen liegen daneben.","パッケージ（zip）または component.json のあるフォルダーを選びます。分割パッケージはどれか一つを選び、残りは同じ場所に置いてください。","패키지(zip) 또는 component.json이 있는 폴더를 고르세요. 분할 패키지는 하나만 고르고 나머지는 같은 폴더에 두세요.","Выберите пакет (zip) или папку с component.json. Для многотомного пакета выберите любой том, остальные держите рядом.","Elija un paquete (zip) o una carpeta con component.json. Si tiene varios volúmenes, elija uno y deje los demás al lado."],
    "i_file":["选择文件","Choose file","Choisir un fichier","Datei wählen","ファイルを選択","파일 선택","Выбрать файл","Elegir archivo"],
    "i_folder":["选择文件夹","Choose folder","Choisir un dossier","Ordner wählen","フォルダーを選択","폴더 선택","Выбрать папку","Elegir carpeta"],
    "i_drop":["也可以把组件包拖进窗口。","You can also drop a package on the window.","Vous pouvez aussi déposer un paquet dans la fenêtre.","Pakete lassen sich auch ins Fenster ziehen.","ウィンドウにドロップすることもできます。","창으로 끌어다 놓아도 됩니다.","Пакет можно также перетащить в окно.","También puede soltar un paquete en la ventana."],
    "i_kind":["类别","Type","Type","Art","種類","종류","Тип","Tipo"],
    "i_packed":["包大小","Package size","Taille du paquet","Paketgröße","パッケージ容量","패키지 크기","Размер пакета","Tamaño del paquete"],
    "i_change":["安装结果","Result","Résultat","Ergebnis","導入内容","설치 결과","Что изменится","Resultado"],
    "i_license":["许可与署名","Licences","Licences","Lizenzen","ライセンス","라이선스","Лицензии","Licencias"],
    "i_target":["安装位置","Location","Emplacement","Ort","導入先","설치 위치","Куда","Ubicación"],
    "a_install":["新安装","New component","Nouveau composant","Neue Komponente","新規導入","새로 설치","Новый компонент","Componente nuevo"],
    "a_update":["替换现有的 {0} 版","Replaces version {0}","Remplace la version {0}","Ersetzt Version {0}","{0} 版を置き換え","{0} 버전을 대체","Заменит версию {0}","Sustituye la versión {0}"],
    "a_repeat":["重新安装同一版本 {0}","Reinstalls version {0}","Réinstalle la version {0}","Installiert Version {0} erneut","同じ {0} 版を再導入","같은 {0} 버전 다시 설치","Повторная установка {0}","Reinstala la versión {0}"],
    "a_older":["换成较早的版本，现有版本为 {0}","Older than the present version {0}","Plus ancien que la version actuelle {0}","Älter als die vorhandene Version {0}","現在の {0} 版より古い版に変更","현재 {0} 버전보다 오래됨","Старее имеющейся версии {0}","Anterior a la versión actual {0}"],
    "a_bundled_wins":["随程序提供的 {0} 版更新，仍会使用自带的版本。","The included version {0} is newer and stays in use.","La version incluse {0} est plus récente et reste utilisée.","Die mitgelieferte Version {0} ist neuer und bleibt in Gebrauch.","付属の {0} 版の方が新しいため、そちらが使われます。","포함된 {0} 버전이 더 새로워 계속 사용됩니다.","Встроенная версия {0} новее и останется в работе.","La versión incluida {0} es más reciente y se seguirá usando."],
    "a_over":["自带的版本会保留，优先使用导入的版本。","The included copy is kept. The imported one takes precedence.","La copie incluse est conservée. La version importée est prioritaire.","Die mitgelieferte Kopie bleibt. Die importierte hat Vorrang.","付属の版は残り、導入した版が優先されます。","포함된 버전은 유지되고 가져온 버전을 우선 사용합니다.","Встроенная копия сохранится, приоритет у импортированной.","La copia incluida se conserva. La importada tiene prioridad."],
    "install":["安装","Install","Installer","Installieren","導入","설치","Установить","Instalar"],
    "i_copy":["正在复制并校验：{0} / {1}","Copying and checking: {0} / {1}","Copie et vérification : {0} / {1}","Kopieren und prüfen: {0} / {1}","コピーと検証：{0} / {1}","복사 및 검사: {0} / {1}","Копирование и проверка: {0} / {1}","Copiando y comprobando: {0} / {1}"],
    "i_done":["已安装 {0} {1}","Installed {0} {1}","Installé {0} {1}","Installiert {0} {1}","導入しました {0} {1}","설치됨 {0} {1}","Установлено {0} {1}","Instalado {0} {1}"],
    "i_off":["组件目前未开启。","The component is currently off.","Le composant est désactivé.","Die Komponente ist noch nicht aktiv.","現在は無効です。","현재 꺼져 있습니다.","Компонент пока выключен.","El componente está desactivado."],
    "i_on":["组件已启用。","The component is enabled.","Le composant est activé.","Die Komponente ist aktiv.","有効になっています。","사용 중입니다.","Компонент включён.","El componente está activado."],
    "i_enable":["启用","Enable","Activer","Aktivieren","有効にする","켜기","Включить","Activar"],
    "i_failed":["没有安装","Not installed","Non installé","Nicht installiert","導入できませんでした","설치되지 않음","Не установлено","No instalado"],
    "i_kept":["原有文件没有改动。","Existing files were not changed.","Les fichiers existants sont intacts.","Vorhandene Dateien blieben unverändert.","既存のファイルは変更されていません。","기존 파일은 그대로입니다.","Имеющиеся файлы не изменены.","Los archivos existentes no han cambiado."],
    "e_absent":["缺少文件：{0}","A file is missing: {0}","Fichier absent : {0}","Datei fehlt: {0}","ファイルがありません：{0}","파일이 없습니다: {0}","Нет файла: {0}","Falta un archivo: {0}"],
    "e_archive":["这不是可用的 zip 组件包，或文件已损坏：{0}","Not a usable zip package, or the file is damaged: {0}","Paquet zip inutilisable ou endommagé : {0}","Kein brauchbares Zip-Paket oder beschädigt: {0}","使用できる zip ではないか破損しています：{0}","사용할 수 없는 zip이거나 손상되었습니다: {0}","Непригодный или повреждённый zip-пакет: {0}","Paquete zip no válido o dañado: {0}"],
    "e_unreadable":["组件清单无法读取。","The component manifest cannot be read.","Le manifeste est illisible.","Das Manifest ist nicht lesbar.","マニフェストを読み取れません。","목록 파일을 읽을 수 없습니다.","Описание компонента не читается.","No se puede leer el manifiesto."],
    "e_format":["不支持清单格式 {0}，请更新程序。","Manifest format {0} is not supported. Update the program.","Format de manifeste {0} non pris en charge. Mettez à jour.","Manifestformat {0} wird nicht unterstützt. Bitte aktualisieren.","マニフェスト形式 {0} は未対応です。本体を更新してください。","목록 형식 {0}은 지원되지 않습니다. 프로그램을 업데이트하세요.","Формат описания {0} не поддерживается. Обновите программу.","El formato {0} no es compatible. Actualice el programa."],
    "e_invalid":["组件清单内容有误：{0}","The component manifest is not valid: {0}","Manifeste non valide : {0}","Das Manifest ist ungültig: {0}","マニフェストの内容に誤りがあります：{0}","목록 내용이 올바르지 않습니다: {0}","Ошибка в описании компонента: {0}","El manifiesto no es válido: {0}"],
    "e_path":["组件包里有不安全的路径：{0}","The package holds an unsafe path: {0}","Chemin non sûr dans le paquet : {0}","Unsicherer Pfad im Paket: {0}","安全でないパスが含まれています：{0}","안전하지 않은 경로가 있습니다: {0}","Небезопасный путь в пакете: {0}","Ruta no segura en el paquete: {0}"],
    "e_type":["组件包里有不允许的文件类型：{0}","The package holds a file type that is not allowed: {0}","Type de fichier interdit : {0}","Unzulässiger Dateityp: {0}","許可されない種類のファイルです：{0}","허용되지 않는 파일 형식입니다: {0}","Недопустимый тип файла: {0}","Tipo de archivo no permitido: {0}"],
    "e_license":["组件包没有附许可或署名文件。","The package has no licence or attribution file.","Aucun fichier de licence ou d’attribution.","Lizenz- oder Quellenangabe fehlt.","ライセンスまたは帰属表示がありません。","라이선스 또는 출처 파일이 없습니다.","В пакете нет файла лицензии или авторства.","Falta el archivo de licencia o atribución."],
    "e_unlisted":["组件包里有清单以外的文件：{0}","The package holds a file the manifest does not list: {0}","Fichier non répertorié dans le paquet : {0}","Datei fehlt im Manifest: {0}","マニフェストにないファイルです：{0}","목록에 없는 파일이 있습니다: {0}","В пакете есть файл вне описания: {0}","Archivo ausente en el manifiesto: {0}"],
    "e_mismatch":["文件与清单不符，可能已损坏：{0}","A file does not match the manifest and may be damaged: {0}","Fichier non conforme, peut-être endommagé : {0}","Datei stimmt nicht mit dem Manifest überein: {0}","ファイルがマニフェストと一致しません：{0}","파일이 목록과 다릅니다. 손상되었을 수 있습니다: {0}","Файл не совпадает с описанием: {0}","Un archivo no coincide y puede estar dañado: {0}"],
    "e_unsafe":["模型文件含有脚本或其他不允许的内容：{0}","A model file holds a script or other content that is not allowed: {0}","Script ou contenu interdit dans un modèle : {0}","Skript oder Unzulässiges in einer Modelldatei: {0}","モデルにスクリプトなど許可されない内容があります：{0}","모델 파일에 스크립트 등 허용되지 않는 내용이 있습니다: {0}","В файле модели скрипт или недопустимые данные: {0}","Un modelo contiene un script u otro contenido no permitido: {0}"],
    "e_space":["磁盘空间不足，还差 {0}。","Not enough disk space. {0} more is needed.","Espace disque insuffisant. Il manque {0}.","Zu wenig Speicherplatz. Es fehlen {0}.","ディスク容量が {0} 不足しています。","디스크 공간이 {0} 부족합니다.","Не хватает места, нужно ещё {0}.","Falta espacio en disco. Se necesitan {0} más."],
    "e_write":["文件写入失败：{0}","A file could not be written: {0}","Échec d’écriture : {0}","Datei konnte nicht geschrieben werden: {0}","書き込みに失敗しました：{0}","파일을 쓰지 못했습니다: {0}","Не удалось записать файл: {0}","No se pudo escribir un archivo: {0}"],
    "e_busy":["文件正被占用，暂时无法更改：{0}","Files are in use and cannot be changed now: {0}","Fichiers utilisés, modification impossible : {0}","Dateien sind in Benutzung: {0}","ファイルが使用中のため変更できません：{0}","파일이 사용 중이라 바꿀 수 없습니다: {0}","Файлы заняты, изменить нельзя: {0}","Archivos en uso, no se pueden cambiar: {0}"],
    "e_cancelled":["已取消安装。","The installation was cancelled.","Installation annulée.","Die Installation wurde abgebrochen.","導入をキャンセルしました。","설치를 취소했습니다.","Установка отменена.","Instalación cancelada."],
    "e_folder":["没有可写的安装位置。","There is no writable place to install to.","Aucun emplacement accessible en écriture.","Kein beschreibbarer Installationsort.","書き込みできる導入先がありません。","쓸 수 있는 설치 위치가 없습니다.","Нет папки, доступной для записи.","No hay una ubicación con permiso de escritura."],
    "e_volume_absent":["同一文件夹里缺少分卷：{0}","A volume is missing from the folder: {0}","Volume absent du dossier : {0}","Ein Paketteil fehlt im Ordner: {0}","同じフォルダーに分割ファイルがありません：{0}","같은 폴더에 분할 파일이 없습니다: {0}","В папке нет тома: {0}","Falta un volumen en la carpeta: {0}"],
    "save_failed":["启用选择没有保存，请检查磁盘空间和写入权限。","The choice could not be saved. Check disk space and permissions.","Choix non enregistré. Vérifiez l’espace et les droits d’écriture.","Auswahl nicht gespeichert. Speicherplatz und Rechte prüfen.","設定を保存できませんでした。空き容量と権限を確認してください。","선택을 저장하지 못했습니다. 디스크 공간과 권한을 확인하세요.","Выбор не сохранён. Проверьте место на диске и права.","No se guardó la elección. Compruebe el espacio y los permisos."],
    "no_preview":["暂时无法预览","No preview available","Aperçu indisponible","Keine Vorschau verfügbar","プレビューできません","미리 볼 수 없습니다","Просмотр недоступен","Vista previa no disponible"],
    "i_again":["选择其他组件包","Choose another package","Choisir un autre paquet","Anderes Paket wählen","別のパッケージを選ぶ","다른 패키지 선택","Выбрать другой пакет","Elegir otro paquete"],
    "i_list":["回到组件列表","Back to components","Retour aux composants","Zurück zu den Komponenten","コンポーネント一覧へ","구성 요소로 돌아가기","К списку компонентов","Volver a componentes"],
    "r_failed":["没有完全卸载","Not fully removed","Suppression incomplète","Nicht vollständig entfernt","削除が完了していません","제거가 완료되지 않음","Удалено не полностью","No se quitó del todo"],
    "r_rest":["其余文件已经删除。关闭正在使用它的程序后，可以再次卸载。","The other files are gone. Close the program that is using it, then remove the component again.","Les autres fichiers sont supprimés. Fermez le programme qui l’utilise, puis recommencez.","Die übrigen Dateien sind gelöscht. Das Programm schließen, das sie verwendet, dann erneut entfernen.","ほかのファイルは削除済みです。使用中のプログラムを閉じてから、もう一度削除してください。","나머지 파일은 삭제되었습니다. 사용 중인 프로그램을 닫고 다시 제거하세요.","Остальные файлы удалены. Закройте программу, которая его использует, и удалите компонент снова.","Los demás archivos se han eliminado. Cierre el programa que lo usa y vuelva a quitarlo."]
}
const INVALID:=["kind","id","name","version","structure","size","digest","duplicate","role","seat","volumes"]

static func say(key:String,values:Array=[])->String:
    return pick(L[key],values) if L.has(key) else text(key,values)

# Wording for one thing differs from the wording for several.
static func count(key:String,number:int,values:Array)->String:
    return say(key+"_one" if number==1 else key,values)

static func problem(row:Dictionary)->String:
    match row.problem:
        "files":return count("p_files",row.missing.size(),[row.missing.size(),row.missing[0]])
        "core":return say("p_core",[row.manifest.core.min])
        "core_max":return say("p_core_max",[row.manifest.core.max])
        "profile":return say("p_profile",[row.manifest.requires.profile])
        "dependency":return say("p_dependency",[", ".join(PackedStringArray(row.manifest.requires.components))])
        "":return ""
    return say("p_"+row.problem)

static func error(result:Dictionary)->String:
    var code:String=result.get("error","invalid")
    var detail:String=result.get("detail","")
    if code in INVALID:code="invalid"
    if L.has("e_"+code):
        var text_:=say("e_"+code,[detail])
        # Without a file to name, the colon before it goes too.
        return text_.rstrip(" :：") if detail.is_empty() else text_
    return say("p_"+code,[detail]) if L.has("p_"+code) else (code+" "+detail).strip_edges()
