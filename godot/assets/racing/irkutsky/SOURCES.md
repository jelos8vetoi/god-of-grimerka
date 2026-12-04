# Иркутский тракт · источники

## Данные карты

© участники [OpenStreetMap](https://www.openstreetmap.org/copyright), [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Исходная выгрузка и изменённый набор, включая ось игрового круга, контуры зданий и леса, доступны в [каталоге исследования](../../../../docs/vacuum_racing/irkutsky_trakt/data/). Изменённый набор хранится в `playable_odbl.json` под ODbL 1.0. Генератор `tools/racing-irkutsky/derive-route.cjs` описывает отбор данных и игровые адаптации. Атрибуция показана в меню при выборе трассы.

## Игровые ресурсы

- [Concrete Panels](https://polyhaven.com/a/concrete_panels), Poly Haven, [CC0](https://polyhaven.com/license). Карта нормалей 1K для панельных фасадов. [Исходный набор](https://api.polyhaven.com/files/concrete_panels).
- [Painted Wooden Bench](https://polyhaven.com/a/painted_wooden_bench), Poly Haven, [CC0](https://polyhaven.com/license). Лавка на площадке самолёта с оригинальными картами 1K. [Исходный набор](https://api.polyhaven.com/files/painted_wooden_bench).
- Трава Grass Medium 01 и куст Shrub 02, панорамы неба и дорожные материалы переиспользованы из проекта. [Зелень и панорамы](../depot/SOURCES.md) · [Дорожные поверхности](../surfaces/SOURCES.md).
- Геометрия самолёта, зданий и сосен собрана в Blender. Исходная сцена с упакованными картами находится в `tools/racing-irkutsky/irkutsky.blend`.

- [Pine Tree 01](https://polyhaven.com/a/pine_tree_01), Rob Tuytel и Rico Cilliers, [CC0](https://polyhaven.com/license). Кора и атлас ветвей 1K. Геометрия деревьев V2 собрана в Blender. Маска хвои объединена с цветом через ImageMagick. [Исходные карты](https://api.polyhaven.com/files/pine_tree_01).
- [Forest Ground 04](https://polyhaven.com/a/forest_ground_04), Rob Tuytel и Rico Cilliers, [CC0](https://polyhaven.com/license). Цвет, карта нормалей и шероховатость 1K для лесной почвы. [Исходные карты](https://api.polyhaven.com/files/forest_ground_04).

Парковки, ремонтный участок, дворовая площадка и арки проезда V3 собраны из собственной геометрии и используют существующие игровые материалы. Схема вариантов проезда находится в `docs/vacuum_racing/irkutsky_trakt/route-v3.svg`.

## Модели событий V4

V-Class, маршрутка, гелиевый баллон, дворник с метлой, мешок и банка смоделированы для проекта в Blender. Сборка из [исходного скрипта](../../../../tools/racing-irkutsky/build_event_props.py) экспортирует GLB с материалами и отдельными осями колёс. Внешние модели и текстуры в этих файлах отсутствуют.

Визуальные референсы — [Mercedes-Benz V-Class](https://www.mercedes-benz.co.uk/passengercars/models/van/v-class/overview.html) и [его габариты](https://www.mercedes-benz-mena.com/iraq/en/services/manuals/v-class-mpv-2026-05-v447-mbux/vehicle-data/information-on-vehicle-dimensions/), [Ford Transit Custom](https://www.youtube.com/watch?v=0YQncpT0If0), [Linde, баллоны с гелием](https://static.prd.echannel.linde.com/wcsstore/UK_BOC_Industrial_Ntl_Store/pdf/downloads/Balloon-grade-helium-2023.pdf). Иллюстрации и фирменные текстуры из этих публикаций в материалы игры не включены. Лесной грунт по-прежнему использует Forest Ground 04 от Poly Haven под CC0.

## Дворовая дрифт-связка

Гаражные секции, ограждённый спорткорт и озеленение подготовлены в Blender в существующем исходнике района. Типология сверена с [проектной декларацией квартала с гаражами на Иркутском тракте, 204](https://akfes.tomsk.ru/files/declaration_irkutski_204_24_03_11.pdf) и [материалами Думы Томска по благоустройству дворов](https://www.duma70.ru/uploads/static_page/38/c9ffa8db0d7d3b30e6554dcf0768f6a4.pdf). Игровая связка — адаптация. Для падения переиспользуется штатный `item_turbo_balloon.glb` из проекта, отмеченный в `godot/docs/TRIPO_PROMPTS_GAMEPLAY.md`, с габаритами прежней игровой зоны баллона. Новые внешние модели или текстуры для связки не добавлены.

## Референсы

- [Л-410 RA-67305 в Томске](https://aviapix.ru/photo/34147/), [снимок борта на RussianPlanes](https://russianplanes.net/id307654), [карточка самолёта](https://russianplanes.net/reginfo/56669) и [открытие площадки у 194Г](https://duma70.ru/na_irkutskom_trakte_proshlo_otkrytie_ploshadki_s_samoletom). Кремовый верх, серо-зелёный низ, бордовая полоса и опоры под колёсами. На заднем плане красно-кремовые секции с остеклением лоджий.
- [Панорама Яндекс Карт у № 194](https://yandex.com/maps/67/tomsk/house/irkutskiy_trakt_194/bEwYdgBgS0MOQFtsfXlzcXhnYQ%3D%3D/). Длинный серо-бежевый корпус, ряды лоджий и деревья перед фасадом.
- [Панорама Яндекс Карт у № 216](https://yandex.com/maps/67/tomsk/house/irkutskiy_trakt_216/bEwYdgBlS0ECQFtsfXlzcHVlYA%3D%3D/). Узкий глухой торец, светлая отделка и красные вертикальные акценты.
- [«Ретросити», 193А](https://retro-city.ru/) · [вид торца и фасада](https://m2.ru/tomsk/novostroyki/zhk-retrocity-10477/). Светлые панели, тёмные полосы остекления, цветная композиция на торце. Игровая композиция на торце нарисована заново.
- [Магистраль и троллейбусная контактная сеть](https://obzor.city/news/669617---v-tomske-v-vyhodnye-izmenitsja-shema-dvizhenija-marshrutok-na-irkutskom-trakte).

Фотографии и панорамы использованы для визуальной сверки. В составе игры используются собственные модели и ресурсы CC0.
