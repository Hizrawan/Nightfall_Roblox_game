-- TEMP: map build transport (removed after the map build)
return game:GetService("HttpService"):JSONDecode([=====]
{
  "id": "guild-plaza",
  "title": "Guild Plaza \u2014 Nightfall lobby (30-player market square)",
  "family": "custom (simulator layout + nature materials)",
  "seed": 41,
  "lighting": "golden (edit only; the game owns Lighting)",
  "floorY": 250,
  "spawn": [
    3000,
    301.5,
    74
  ],
  "agent": {
    "radius": 1.75,
    "height": 5
  },
  "center": [
    3000,
    300,
    0
  ],
  "pois": [
    {
      "name": "spawn",
      "pos": [
        3000,
        301.5,
        74
      ]
    },
    {
      "name": "gathering zone",
      "pos": [
        3000,
        301.5,
        -58
      ]
    },
    {
      "name": "market fountain south",
      "pos": [
        3000,
        301.5,
        36
      ]
    },
    {
      "name": "shop front",
      "pos": [
        3029,
        301.5,
        20
      ]
    },
    {
      "name": "locker front",
      "pos": [
        2971,
        301.5,
        20
      ]
    },
    {
      "name": "mission board front",
      "pos": [
        2981,
        301.5,
        -4
      ]
    },
    {
      "name": "leaderboard wall front",
      "pos": [
        3019,
        301.5,
        -4
      ]
    },
    {
      "name": "tutorial portal front",
      "pos": [
        2981.5,
        301.5,
        43
      ]
    },
    {
      "name": "class station front",
      "pos": [
        3018.5,
        301.5,
        43
      ]
    },
    {
      "name": "guild hall door",
      "pos": [
        2960,
        301.5,
        -60
      ]
    },
    {
      "name": "forge door",
      "pos": [
        3040,
        301.5,
        -60
      ]
    },
    {
      "name": "keep gate",
      "pos": [
        3000,
        301.5,
        -80
      ]
    }
  ],
  "shots": [
    {
      "name": "spawn_view",
      "cam": [
        3000,
        307,
        80
      ],
      "look": [
        3000,
        309,
        -30
      ]
    },
    {
      "name": "hero",
      "cam": [
        3145,
        392,
        165
      ],
      "look": [
        3000,
        306,
        -8
      ]
    },
    {
      "name": "plaza_eye",
      "cam": [
        3000,
        305.5,
        -40
      ],
      "look": [
        3000,
        304,
        50
      ]
    },
    {
      "name": "market_fountain",
      "cam": [
        3018,
        306,
        43
      ],
      "look": [
        3000,
        304,
        20
      ]
    },
    {
      "name": "station_shop",
      "cam": [
        3018,
        305.5,
        30
      ],
      "look": [
        3035,
        306.5,
        20
      ]
    },
    {
      "name": "station_locker",
      "cam": [
        2982,
        305.5,
        30
      ],
      "look": [
        2965,
        306.5,
        20
      ]
    },
    {
      "name": "station_board",
      "cam": [
        2992,
        305,
        4
      ],
      "look": [
        2977,
        306,
        -9
      ]
    },
    {
      "name": "station_champions",
      "cam": [
        3008,
        305,
        4
      ],
      "look": [
        3023,
        306,
        -9
      ]
    },
    {
      "name": "station_portal",
      "cam": [
        2985,
        305,
        36
      ],
      "look": [
        2976,
        307,
        50
      ]
    },
    {
      "name": "station_class",
      "cam": [
        3015,
        305,
        36
      ],
      "look": [
        3024,
        307,
        50
      ]
    },
    {
      "name": "gathering_court",
      "cam": [
        3000,
        306,
        -32
      ],
      "look": [
        3000,
        310,
        -80
      ]
    },
    {
      "name": "keep_gate",
      "cam": [
        3000,
        305,
        -52
      ],
      "look": [
        3000,
        318,
        -86
      ]
    },
    {
      "name": "guildhall",
      "cam": [
        2972,
        307,
        -44
      ],
      "look": [
        2958,
        310,
        -62
      ]
    },
    {
      "name": "forge",
      "cam": [
        3028,
        307,
        -44
      ],
      "look": [
        3042,
        309,
        -62
      ]
    },
    {
      "name": "island_below",
      "cam": [
        3075,
        252,
        150
      ],
      "look": [
        3000,
        288,
        -5
      ]
    },
    {
      "name": "top_down",
      "cam": [
        3001,
        520,
        1
      ],
      "look": [
        3000,
        300,
        1
      ]
    }
  ],
  "notes": "Dresses the 180x180 LobbyBuilder platform (WorldConfig.Lobby: contracts LobbyZone 34x34 at z-58, stations in a ring radius ~38 around market centre 0,+20, LobbySpawn 16x16 at z+74, glass walls at +/-90). Six distinct themed station buildings, guild hall NW, open forge NE, keep gate + towers N, central fountain, 12 lamps. No terrain writes, no Lighting preset. Base cobble top y300.10; court/path/disc top 300.17; spawn apron top 301.06; blue zone floor top 300.20 stays visible in the court."
}

]===])
