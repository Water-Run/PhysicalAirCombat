# SPDX-License-Identifier: GPL-3.0-or-later
extends RefCounted
## Wording for components, shared by the program and the launcher. Finished
## sentences come out of here, so controls showing them turn off automatic
## translation. Columns: zh_CN, en, fr, de, ja, ko, ru, es. Traditional
## Chinese is converted from the first column like everywhere else.
const UI=preload("res://ui_language.gd")
const COLUMNS:=["zh_CN","en","fr","de","ja","ko","ru","es"]
const T:={
    "need_core":["找不到核心飞行数据，请检查安装目录是否完整。","The core flight data is missing. Check that the installation is complete.","Les données de vol du programme sont introuvables. Vérifiez l’installation.","Die Flugdaten des Programms fehlen. Bitte die Installation prüfen.","基本の飛行データが見つかりません。インストール先を確認してください。","기본 비행 데이터를 찾을 수 없습니다. 설치 폴더를 확인하세요.","Не найдены основные полётные данные. Проверьте установку.","Faltan los datos de vuelo básicos. Compruebe la instalación."],
    "need_landscape":["还缺一个启用的地景。","No landscape is enabled.","Aucun paysage n’est activé.","Keine Landschaft ist aktiviert.","有効な地景がありません。","사용 중인 지형이 없습니다.","Не включён ни один ландшафт.","No hay ningún paisaje activado."],
    "need_aircraft":["还缺一个启用的机模。","No aircraft is enabled.","Aucun avion n’est activé.","Kein Flugzeug ist aktiviert.","有効な機体がありません。","사용 중인 기체가 없습니다.","Не включён ни один самолёт.","No hay ningún avión activado."],
    "need_pilot":["已启用的机模都只能由 AI 驾驶。还需启用一架带驾驶席的机型。","The enabled aircraft are flown by the AI only. Enable one with a pilot seat.","Les avions activés sont réservés à l’IA. Activez-en un avec poste de pilotage.","Die aktivierten Flugzeuge steuert nur die KI. Eines mit Pilotenplatz aktivieren.","有効な機体は AI 専用です。操縦席のある機体を有効にしてください。","사용 중인 기체는 모두 AI 전용입니다. 조종석이 있는 기체를 켜세요.","Включены только самолёты для ИИ. Включите самолёт с кабиной пилота.","Los aviones activados son solo para la IA. Active uno con puesto de pilotaje."],
    "open_launcher":["打开启动器","Open launcher","Ouvrir le lanceur","Launcher öffnen","ランチャーを開く","런처 열기","Открыть лаунчер","Abrir lanzador"],
    "back_to_launcher":["返回启动器","Back to launcher","Retour au lanceur","Zurück zum Launcher","ランチャーに戻る","런처로 돌아가기","Вернуться в лаунчер","Volver al lanzador"],
    "quit":["退出","Quit","Quitter","Beenden","終了","종료","Выход","Salir"],
    "replay_lacks":["无法播放这份回放。缺少机模 {0}。请在启动器中安装或启用后再试。","This replay needs {0}. Install or enable it in the launcher, then try again.","Cet enregistrement requiert {0}. Installez-le ou activez-le dans le lanceur.","Diese Aufzeichnung benötigt {0}. Bitte im Launcher installieren oder aktivieren.","この記録には {0} が必要です。ランチャーで導入または有効化してください。","이 기록에는 {0} 기체가 필요합니다. 런처에서 설치하거나 켜세요.","Для этой записи нужен {0}. Установите или включите его в лаунчере.","Esta grabación necesita {0}. Instálelo o actívelo en el lanzador."],
    "room_lacks":["已退出房间。本机缺少机模 {0}。请在启动器中安装或启用后再加入。","Left the room. This computer lacks {0}. Install or enable it in the launcher first.","Salon quitté. Il manque {0}. Installez-le ou activez-le d’abord dans le lanceur.","Raum verlassen. Es fehlt {0}. Bitte zuerst im Launcher installieren oder aktivieren.","ルームを退出しました。{0} がありません。ランチャーで導入または有効化してください。","방에서 나왔습니다. {0} 기체가 없습니다. 런처에서 먼저 설치하거나 켜세요.","Вы вышли из комнаты. Нет {0}. Сначала установите или включите в лаунчере.","Ha salido de la sala. Falta {0}. Instálelo o actívelo antes en el lanzador."],
    "refused_on_ground":["{0}：飞机在地面上，未执行。","{0}: not available on the ground.","{0} : impossible au sol.","{0}: am Boden nicht möglich.","{0}：地上では操作できません。","{0}: 지상에서는 작동하지 않습니다.","{0}: на земле недоступно.","{0}: no disponible en tierra."],
    "refused_airborne":["{0}：飞行中不能操作。","{0}: not available in flight.","{0} : impossible en vol.","{0}: im Flug nicht möglich.","{0}：飛行中は操作できません。","{0}: 비행 중에는 작동하지 않습니다.","{0}: в полёте недоступно.","{0}: no disponible en vuelo."],
    "refused_moving":["{0}：滑行速度过快，请先减速。","{0}: slow down first.","{0} : ralentissez d’abord.","{0}: zuerst langsamer rollen.","{0}：先に減速してください。","{0}: 먼저 속도를 줄이세요.","{0}: сначала снизьте скорость.","{0}: reduzca primero la velocidad."],
    "refused_not_fitted":["{0}：本机没有这项设备。","{0}: not fitted to this aircraft.","{0} : absent de cet avion.","{0}: in diesem Flugzeug nicht eingebaut.","{0}：この機体には装備されていません。","{0}: 이 기체에는 없는 장비입니다.","{0}: на этом самолёте не установлено.","{0}: este avión no lo lleva."],
    "refused_used":["{0}：已经用完。","{0}: none left.","{0} : épuisé.","{0}: aufgebraucht.","{0}：残っていません。","{0}: 남은 것이 없습니다.","{0}: закончилось.","{0}: agotado."],
    "refused_nothing":["{0}：没有可操作的对象。","{0}: nothing to act on.","{0} : aucun élément concerné.","{0}: nichts vorhanden.","{0}：対象がありません。","{0}: 대상이 없습니다.","{0}: нет подходящих объектов.","{0}: no hay nada que accionar."],
}

static func text(key:String,values:Array=[])->String:
    return pick(T[key],values) if T.has(key) else key

static func pick(row:Array,values:Array=[])->String:
    var column:=COLUMNS.find(UI.language)
    var value:String=row[column] if column>=0 else row[0] if UI.language=="zh_TW" else row[1]
    if UI.language=="zh_TW":value=UI.SCRIPT.convert(value,"zh_TW")
    for i in values.size():value=value.replace("{%d}"%i,str(values[i]))
    return value

static func needs(lacks:PackedStringArray)->String:
    var lines:=PackedStringArray()
    for code in lacks:lines.append(text("need_"+code))
    return "\n".join(lines)
