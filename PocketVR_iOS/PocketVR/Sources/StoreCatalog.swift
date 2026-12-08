import Foundation

/// Full Android-parity PocketVR OS application & built-in VR game catalog.
enum StoreCatalog {
    static let builtInItems: [StoreItemModel] = [
        StoreItemModel(
            id: "vrgameshub",
            title: "Beat Saber VR",
            category: "Ритм-экшен VR",
            url: "native://vrgameshub",
            iconType: "SABER",
            description: "Музыка в такт, неоновые кубы 115, стены и дуал-сабли в руках!"
        ),
        StoreItemModel(
            id: "basket100",
            title: "Basket & Future Pong VR",
            category: "Спорт / Аркада VR",
            url: "native://futurepong",
            iconType: "BASKET",
            description: "Космический 3D-понг и броски мяча в кольцо руками!"
        ),
        StoreItemModel(
            id: "candyhunt",
            title: "Fruit & Candy Ninja VR",
            category: "Приключение VR",
            url: "native://candyhunt",
            iconType: "NINJA",
            description: "Разрезайте фрукты и кристаллы взмахами рук!"
        ),
        StoreItemModel(
            id: "archery",
            title: "Лук и стрелы VR",
            category: "Тир / Баллистика",
            url: "native://archery",
            iconType: "TARGET",
            description: "Натягивайте тетиву и сбивайте движущиеся мишени!"
        ),
        StoreItemModel(
            id: "airhockey",
            title: "Аэрохоккей 3D vs ИИ",
            category: "Спорт / Настолка",
            url: "native://airhockey",
            iconType: "BASKET",
            description: "Быстрые матчи против ИИ-бота на неоновом столе с физикой шайбы!"
        ),
        StoreItemModel(
            id: "gravity",
            title: "N-Body Космос: Гравитация",
            category: "Песочница / Космос",
            url: "native://gravity",
            iconType: "ENV",
            description: "Запускайте планеты вокруг звезды и наблюдайте 3D-орбиты!"
        ),
        StoreItemModel(
            id: "fpvdrone",
            title: "FPV Мини-дрон",
            category: "Гонки / Аркада VR",
            url: "native://fpvdrone",
            iconType: "SABER",
            description: "Управляйте 3D-квадрокоптером и пролетайте сквозь неоновые кольца!"
        ),
        StoreItemModel(
            id: "horror",
            title: "Хоррор: Фонарик в темноте",
            category: "Хоррор / Фонарик",
            url: "native://horror",
            iconType: "TARGET",
            description: "Светите фонариком на тени в темноте, пока не подкрались близко!"
        ),
        StoreItemModel(
            id: "minecraft",
            title: "Mineforge VR Blocks",
            category: "Воксели / Строительство",
            url: "native://mineforge",
            iconType: "TARGET",
            description: "Копай воксели руками, строй цветные 3D-блоки и башни!"
        ),
        StoreItemModel(
            id: "handbox",
            title: "HandBox: Sandbox for Hands",
            category: "Песочница с руками",
            url: "native://handbox",
            iconType: "CATCH",
            description: "Физическая песочница: хватай и толкай предметы руками!"
        ),
        StoreItemModel(
            id: "handparticle",
            title: "HandParticle VR",
            category: "Интерактив / Частицы",
            url: "native://handparticle",
            iconType: "CATCH",
            description: "Генерация сияющих квантовых частиц от кончиков пальцев!"
        ),
        StoreItemModel(
            id: "ballshooter",
            title: "BallShooterVR (Finger Gun)",
            category: "Шутер VR / Пальцы",
            url: "native://ballshooter",
            iconType: "TARGET",
            description: "Стрельба по летающим мишеням щипком/пальцами!"
        ),
        StoreItemModel(
            id: "youtube",
            title: "YouTube VR (SBS)",
            category: "Видео / Онлайн",
            url: "https://m.youtube.com",
            iconType: "WEB",
            description: "Видео и 360° ролики прямо внутри стерео-браузера VR"
        ),
        StoreItemModel(
            id: "google",
            title: "Google Браузер VR",
            category: "Интернет / Поиск",
            url: "https://www.google.com",
            iconType: "WEB",
            description: "Полноценный веб-серфинг внутри VR-очков"
        ),
        StoreItemModel(
            id: "vk",
            title: "VK (ВКонтакте VR)",
            category: "Соцсеть / Видео",
            url: "https://m.vk.com",
            iconType: "WEB",
            description: "Лента, музыка и видео VK в стерео-окне"
        ),
        StoreItemModel(
            id: "telegram",
            title: "Telegram Web VR",
            category: "Мессенджер",
            url: "https://web.telegram.org",
            iconType: "WEB",
            description: "Чаты и каналы прямо в пространстве"
        ),
        StoreItemModel(
            id: "vrchat",
            title: "VRChat Mobile (Внутри VR)",
            category: "VR Соцсеть / Онлайн",
            url: "https://vrchat.com/home",
            iconType: "CATCH",
            description: "Аккаунт, друзья и миры VRChat в стерео-режиме SBS!"
        ),
        StoreItemModel(
            id: "roblox",
            title: "Roblox VR (Внутри VR)",
            category: "Метаверс / Онлайн",
            url: "https://www.roblox.com/home",
            iconType: "TARGET",
            description: "Плейсы и профиль Roblox внутри VR-браузера!"
        )
    ]

    static func allItems(prefs: PrefsStore = .shared) -> [StoreItemModel] {
        builtInItems + prefs.customApps
    }
}
