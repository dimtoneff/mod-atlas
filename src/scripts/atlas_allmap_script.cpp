/*
 * mod-atlas — atlas_allmap_script.cpp
 * Triggers dungeon population when a player enters the instance map, and
 * summons a map run's rifts and cache from that map's own update.
 */

#include "ScriptMgr.h"
#include "Map.h"
#include "Player.h"
#include "AtlasMgr.h"
#include "AtlasConfig.h"
#include "Chat.h"
#include "Log.h"

using namespace Atlas;

class atlas_allmap_script : public AllMapScript
{
public:
    atlas_allmap_script() : AllMapScript("atlas_allmap_script") {}

    // Cheap for every other map: an atomic count says whether anything waits.
    void OnMapUpdate(Map* map, uint32 /*diff*/) override
    {
        sAtlasMgr->ProcessMapSpawns(map);
    }

    void OnPlayerEnterAll(Map* map, Player* player) override
    {
        if (!sAtlasConfig->IsEnabled() || !map || !player)
            return;

        // Only care about dungeon maps
        if (!map->IsDungeon())
            return;

        Session* session = sAtlasMgr->GetSessionByPlayer(player->GetGUID());
        if (!session || !AtlasMgr::IsOnSessionMap(*session, map))
        {
            LOG_DEBUG("module.atlas", "Atlas: OnPlayerEnterAll — {} entered map {} but has no session there",
                player->GetName(), map->GetId());
            return;
        }

        uint32 const sessionId = session->SessionId;
        LOG_INFO("module.atlas", "Atlas: OnPlayerEnterAll — {} entered map {} (session {} state {} mapId {} mobs {} bosses {})",
            player->GetName(), map->GetId(), sessionId,
            static_cast<int>(session->State), session->MapId,
            session->TotalMobs, session->TotalBosses);

        // The run's sky and fog, on every arrival (PLAN 1.6).
        if (map->GetId() == session->MapId)
            sAtlasMgr->OnPlayerEnteredRunMap(player);

        if (session->State != SessionState::InProgress)
            return;

        InstanceMap* instance = map->ToInstanceMap();
        if (!instance)
            return;

        // Only populate once — guard against duplicate triggers.
        // The Update tick also triggers populate as a reliable fallback.
        if (session->TotalMobs > 0 || session->TotalBosses > 0)
            return;

        if (!sAtlasMgr->BindSessionInstance(sessionId, map->GetId(), instance->GetInstanceId()))
            return;

        Session* live = sAtlasMgr->GetSession(sessionId);
        if (!live || live->TotalMobs > 0 || live->TotalBosses > 0)
            return;

        ChatHandler(player->GetSession()).PSendSysMessage(
            "{} The echo takes shape around you...", CHAT_PREFIX);

        sAtlasMgr->PopulateDungeon(live, instance);

        LOG_INFO("module.atlas", "Atlas: Session {} — populated via OnPlayerEnterAll (player {}, map {}, mobs {}, bosses {})",
            live->SessionId, player->GetName(), map->GetId(),
            live->TotalMobs, live->TotalBosses);

        ChatHandler(player->GetSession()).SendSysMessage(AtlasMgr::PopulationNotice(*live));
    }
};

void AddSC_atlas_allmap_script()
{
    new atlas_allmap_script();
}
