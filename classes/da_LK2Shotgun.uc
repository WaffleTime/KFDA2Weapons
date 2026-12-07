// ============================================================================
//	DA2.da_weapons_LK2Shotgun:
//	By: aBsOlUt, Dante
// ============================================================================

class da_LK2Shotgun extends KFWeaponShotgun;

var() name Idle1; //Idle animation 1 (Fidgit1)
var() name Idle2; //Idle animation 2 (Fidgit2)
var() float LastFidgitTime;
var() float TweenTime;
var bool bWideSpread;

// Fixed-length shotgun reload: one Start anim, a looping per-shell anim, one End anim.
var() float ReloadStartRate;       // Seconds before the first shell loop begins
var() float ReloadEndRate;         // Length of the End anim
var() float ReloadEndEmptyRate;    // Length of the End anim when chambering (empty reload)
var() float NextShellRate;         // Wait after a shell is inserted before the next loop anim starts
var() name  ReloadStartAnim;
var() name  ReloadEndAnim;
var() name  ReloadEndEmptyAnim;

var bool bEmptyReload;             // This reload started with an empty magazine
var bool bGotoNextShell;           // Server only: next tick should start a loop anim (or finish)
var bool bFinishReload;            // End anim is playing (server + owning client)

replication
{
    // Retail KFWeapon already replicates ReloadMeNow, ClientReload, ClientFinishReloading,
    // ServerInterruptReload and ClientInterruptReload. Only the new calls are listed.
    reliable if (Role == ROLE_Authority)
        ClientPlayReloadLoop, ClientReloadEnd;
}

simulated function PlayIdle()
{
    super.PlayIdle();
    if (ClientState == WS_ReadyToFire && !bIsReloading && !bAimingRifle && LastFidgitTime<Level.TimeSeconds) 
    {
        LastFidgitTime = Level.TimeSeconds + 25 + frand() * 15; //* 5
        if (frand() < 0.5 && hasAnim(Idle1))
            playAnim(Idle1, ReloadAnimRate, TweenTime);
        else if (hasAnim(Idle2))
            playAnim(Idle2, ReloadAnimRate, TweenTime);
    }
}

// Retail only swaps to the iron idle when the current anim is IdleAnim (OnZoomInFinished), so a
// fidget that is playing when you aim keeps going. Cut it as soon as we start zooming in.
simulated function ZoomIn(bool bAnimateTransition)
{
    local name CurAnim;
    local float CurFrame, CurRate;

    Super.ZoomIn(bAnimateTransition);

    if (bAimingRifle && ClientState == WS_ReadyToFire && !bIsReloading)
    {
        GetAnimParams(0, CurAnim, CurFrame, CurRate);

        if (CurAnim == Idle1 || CurAnim == Idle2)
            PlayIdle();     // bAimingRifle is true now, so this loops IdleAimAnim (no new fidget)
    }
}

simulated function BringUp(optional Weapon PrevWeapon)
{
    Super.BringUp(PrevWeapon);
    if ( Instigator.IsLocallyControlled() && ((Mesh!=None) && SelectAnim == 'Ready' && HasAnim('Select')) ) // At this point, go back to the standard Select anim
    {
        SelectAnim = 'Select';
        BringUpTime = 0.33;
    }
}

// ---------------------------------------------------------------------------
//  Reload speed helpers (perk modifier)
// ---------------------------------------------------------------------------
simulated function float GetReloadMultiplier()
{
    local KFPlayerReplicationInfo KFPRI;

    if (Instigator != none)
        KFPRI = KFPlayerReplicationInfo(Instigator.PlayerReplicationInfo);

    if (KFPRI != none && KFPRI.ClientVeteranSkill != none)
        return KFPRI.ClientVeteranSkill.Static.GetReloadSpeedModifier(KFPRI, self);

    return 1.0;
}

// Times get divided by the multiplier...
simulated function float NewReloadRate(float Rate)
{
    return Rate / GetReloadMultiplier();
}

// ...anim rates get multiplied by it
simulated function float ReloadAnimRateMod(float Rate)
{
    return Rate * GetReloadMultiplier();
}

// ---------------------------------------------------------------------------
//  +1 mechanic
//  A reload that starts with a shell already chambered tops up to MagCapacity + 1.
//  A reload from empty only fills MagCapacity (the chambered shell comes out of the tube).
// ---------------------------------------------------------------------------
simulated function int GetMaxMag()
{
    if (bEmptyReload)
        return MagCapacity;

    return MagCapacity + 1;
}

// Copy of retail AllowReload with the +1 allowance
simulated function bool AllowReload()
{
    UpdateMagCapacity(Instigator.PlayerReplicationInfo);

    if (!Instigator.IsHumanControlled())
    {
        return !bIsReloading && MagAmmoRemaining <= MagCapacity && AmmoAmount(0) > MagAmmoRemaining;
    }

    return !(FireMode[0].IsFiring() || FireMode[1].IsFiring() || bIsReloading || ClientState == WS_BringUp
            || MagAmmoRemaining >= MagCapacity + 1 || AmmoAmount(0) <= MagAmmoRemaining
            || (FireMode[0].NextFireTime - Level.TimeSeconds) > 0.1);
}

// ---------------------------------------------------------------------------
//  Reload start
// ---------------------------------------------------------------------------
exec function ReloadMeNow()
{
    if (!AllowReload())
        return;

    if (bHasAimingMode && bAimingRifle)
    {
        FireMode[1].bIsFiring = False;

        ZoomOut(false);
        if (Role < ROLE_Authority)
            ServerZoomOut(false);
    }

    bIsReloading = true;
    ReloadTimer = Level.TimeSeconds;
    ReloadRate = NewReloadRate(ReloadStartRate);

    bEmptyReload = (MagAmmoRemaining == 0);
    bGotoNextShell = true;
    bFinishReload = false;
    NumLoadedThisReload = 0;

    ClientReload();
    Instigator.SetAnimAction(WeaponReloadAnim);

    if (Level.Game.NumPlayers > 1 && KFGameType(Level.Game).bWaveInProgress && KFPlayerController(Instigator.Controller) != none &&
        Level.TimeSeconds - KFPlayerController(Instigator.Controller).LastReloadMessageTime > KFPlayerController(Instigator.Controller).ReloadMessageDelay)
    {
        KFPlayerController(Instigator.Controller).Speech('AUTO', 2, "");
        KFPlayerController(Instigator.Controller).LastReloadMessageTime = Level.TimeSeconds;
    }
}

// Runs on the owning client (and locally on listen/standalone): plays the Start anim
simulated function ClientReload()
{
    if (bHasAimingMode && bAimingRifle)
    {
        FireMode[1].bIsFiring = False;

        ZoomOut(false);
        if (Role < ROLE_Authority)
            ServerZoomOut(false);
    }

    bIsReloading = true;
    bEmptyReload = (MagAmmoRemaining == 0);
    bFinishReload = false;

    PlayAnim(ReloadStartAnim, ReloadAnimRateMod(ReloadAnimRate), 0.1);
}

// Server -> owning client: start one shell-loop anim
simulated function ClientPlayReloadLoop()
{
    // High ping: this can arrive after the reload was already interrupted locally. Playing the
    // loop now would overwrite the End/EndEmpty or fire anim that is already running.
    if (!bIsReloading)
        return;

    PlayAnim(ReloadAnim, ReloadAnimRateMod(ReloadAnimRate), 0.1);
}

// ---------------------------------------------------------------------------
//  Reload end
// ---------------------------------------------------------------------------

// Play the End anim. Only the chamber anim (EndEmpty) blocks firing until it's done; the normal
// End anim can be shot through. Safe to call on any machine.
simulated function PlayReloadEnd(bool bChamber)
{
    local name EndAnim;
    local float EndRate;

    if (bChamber)
    {
        EndAnim = ReloadEndEmptyAnim;
        EndRate = ReloadEndEmptyRate;
    }
    else
    {
        EndAnim = ReloadEndAnim;
        EndRate = ReloadEndRate;
    }

    if (Level.NetMode != NM_DedicatedServer)
        PlayAnim(EndAnim, ReloadAnimRateMod(ReloadAnimRate), 0.1);

    if (bChamber)
        FireMode[0].NextFireTime = Level.TimeSeconds + NewReloadRate(EndRate);
}

// Server only: magazine is full / out of ammo, wind the reload down
function BeginReloadEnd()
{
    local bool bChamber;

    bChamber = bEmptyReload && MagAmmoRemaining > 0;

    ReloadTimer = Level.TimeSeconds;
    if (bChamber)
        ReloadRate = NewReloadRate(ReloadEndEmptyRate);
    else
        ReloadRate = NewReloadRate(ReloadEndRate);

    bGotoNextShell = false;
    bFinishReload = true;

    ClientReloadEnd(bChamber);
}

// Server -> owning client. bChamber is sent explicitly so the client doesn't depend on
// MagAmmoRemaining having replicated yet.
simulated function ClientReloadEnd(bool bChamber)
{
    // Same race: a late End RPC must not restart or replace an interrupt that was handled locally
    if (!bIsReloading)
        return;

    bFinishReload = true;
    PlayReloadEnd(bChamber);
}

simulated function ClientFinishReloading()
{
    bFinishReload = false;
    bEmptyReload = false;
    Super.ClientFinishReloading();
}

// ---------------------------------------------------------------------------
//  Interrupting (firing / weapon switch). Retail calls these from KFWeapon.InterruptReload.
//  We don't call Super: the base versions PlayIdle() which would cut off our anims.
//
//  Normal reload:   interrupting is silent, so you can fire at any point, including during the
//                   End anim (ReloadEndAnim), and the fire anim takes over.
//  Chamber reload:  (started empty) interrupting plays EndEmpty and blocks firing until it's done.
// ---------------------------------------------------------------------------

// This reload finishes with the chamber anim (EndEmpty)
simulated function bool IsChamberEnd()
{
    return bEmptyReload && MagAmmoRemaining > 0;
}

// Called by the fire class when the player tries to shoot mid-reload.
// Returns true if the shot may go off right now.
simulated function bool InterruptForFire()
{
    local bool bChamber;

    bChamber = IsChamberEnd();

    InterruptReload();      // no-op while EndEmpty is already playing

    return !bChamber;
}

simulated function bool InterruptReload()
{
    // The chamber anim must play out
    if (bIsReloading && bFinishReload && IsChamberEnd())
        return false;

    return Super.InterruptReload();
}

simulated function ServerInterruptReload()
{
    local bool bChamber;

    if (!bIsReloading)
        return;

    bChamber = IsChamberEnd();
    if (bFinishReload && bChamber)
        return;

    bDoSingleReload = false;
    bIsReloading = false;
    bReloadEffectDone = false;
    bGotoNextShell = false;
    bFinishReload = false;

    if (bChamber)
        PlayReloadEnd(true);
}

simulated function ClientInterruptReload()
{
    local bool bChamber;

    if (!bIsReloading)
        return;

    bChamber = IsChamberEnd();

    bIsReloading = false;
    bFinishReload = false;

    if (bChamber)
        PlayReloadEnd(true);
}

// Give the chamber anim time to play if we're put down mid empty-reload
simulated function bool PutDown()
{
    if (bIsReloading && !bFinishReload && bEmptyReload && MagAmmoRemaining > 0)
        DownDelay += NewReloadRate(ReloadEndEmptyRate);

    return Super.PutDown();
}

// ---------------------------------------------------------------------------
//  The reload state machine (server side)
//
//    Start anim --> [bGotoNextShell] --> Loop anim --> insert shell --> wait NextShellRate
//                        ^                                                    |
//                        +----------------------------------------------------+
//    when full / out of ammo: End anim --> [bFinishReload] --> ActuallyFinishReloading
// ---------------------------------------------------------------------------
simulated function WeaponTick(float dt)
{
    local float LastSeenSeconds;

    if (bHasAimingMode)
    {
        if (bForceLeaveIronsights)
        {
            if (bAimingRifle)
            {
                ZoomOut(true);

                if (Role < ROLE_Authority)
                    ServerZoomOut(false);
            }

            bForceLeaveIronsights = false;
        }

        if (ForceZoomOutTime > 0)
        {
            if (bAimingRifle)
            {
                if (Level.TimeSeconds - ForceZoomOutTime > 0)
                {
                    ForceZoomOutTime = 0;

                    ZoomOut(true);

                    if (Role < ROLE_Authority)
                        ServerZoomOut(false);
                }
            }
            else
            {
                ForceZoomOutTime = 0;
            }
        }
    }

    if ((Level.NetMode == NM_Client) || Instigator == None || KFFriendlyAI(Instigator.Controller) == none && Instigator.PlayerReplicationInfo == None)
        return;

    // Turn the torch off on death / battery expenditure
    if (FlashLight != none)
    {
        AdjustLightGraphic();

        if (FlashLight.bHasLight)
        {
            if (Instigator.Health <= 0 || KFHumanPawn(Instigator).TorchBatteryLife <= 0 || Instigator.PendingWeapon != none)
            {
                KFHumanPawn(Instigator).bTorchOn = false;
                ServerSpawnLight();
            }
        }
    }

    UpdateMagCapacity(Instigator.PlayerReplicationInfo);

    if (!bIsReloading)
    {
        if (!Instigator.IsHumanControlled())
        {
            LastSeenSeconds = Level.TimeSeconds - Instigator.Controller.LastSeenTime;
            if (MagAmmoRemaining == 0 || ((LastSeenSeconds >= 5 || LastSeenSeconds > MagAmmoRemaining) && MagAmmoRemaining < MagCapacity))
                ReloadMeNow();
        }
    }
    else
    {
        if ((Level.TimeSeconds - ReloadTimer) >= ReloadRate)
        {
            if (bFinishReload)
            {
                // End anim is done
                bFinishReload = false;
                bGotoNextShell = false;
                ActuallyFinishReloading();
                return;
            }

            if (bGotoNextShell)
            {
                // Full, or nothing left in reserve -> wrap up
                if (MagAmmoRemaining >= GetMaxMag() || MagAmmoRemaining >= AmmoAmount(0))
                {
                    BeginReloadEnd();
                    return;
                }

                // Start the next shell loop anim. The shell itself is inserted when it finishes.
                ReloadTimer = Level.TimeSeconds;
                ReloadRate = NewReloadRate(default.ReloadRate);
                bGotoNextShell = false;
                ClientPlayReloadLoop();
                return;
            }

            // Loop anim reached the insertion point
            AddReloadedAmmo();
            NumLoadedThisReload++;

            Instigator.SetAnimAction(WeaponReloadAnim);

            // Don't finish here, the next tick decides whether to loop again or play End. That way the
            // weapon doesn't snap to idle the instant the last shell goes in.
            ReloadTimer = Level.TimeSeconds;
            ReloadRate = NewReloadRate(NextShellRate);
            bGotoNextShell = true;
        }
        else if (!bReloadEffectDone && Level.TimeSeconds - ReloadTimer >= ReloadRate / 2)
        {
            bReloadEffectDone = true;
            ClientReloadEffects();
        }
    }
}

// Use alt fire to switch fire modes
simulated function AltFire(float F)
{
    if(ReadyToFire(0))
    {
        DoToggle();
    }
}

// Toggle semi/auto fire
simulated function DoToggle ()
{
     local PlayerController Player;
     Player = Level.GetLocalPlayerController();
     if ( Player!=None )
     {
          bWideSpread = !bWideSpread;
          if (bWideSpread )
          {
               Player.ReceiveLocalizedMessage(class'KFDA2Weapons.da_LK2SwitchMessage',1);
               ItemName="(Semi) "$default.ItemName;
          }
          else
          {
               Player.ReceiveLocalizedMessage(class'KFDA2Weapons.da_LK2SwitchMessage',0);
               ItemName="(Auto) "$default.ItemName;		
          }
     }

     PlayOwnedSound(ToggleSound,SLOT_None,2.0,,,,false);

     ServerChangeFireMode(bWideSpread);
}

// Set the new fire mode on the server
function ServerChangeFireMode(bool bNewbWideSpread)
{
    bWideSpread = bNewbWideSpread;
}

exec function SwitchModes()
{
     DoToggle();
}

defaultproperties
{
     // --- Reload ------------------------------------------------------------
     MagCapacity=8
     ReloadStartRate=0.171 //6 frames 35 fps
     ReloadRate=0.4 // Loop anim: time until the shell is inserted
     ReloadEndRate=0.3 //18 frames 60 fps
     ReloadEndEmptyRate=0.95 //38 frames 40 fps
     NextShellRate=0.11
     ReloadStartAnim="Reload_Start"
     ReloadAnim="Reload_Mid"
     ReloadEndAnim="Reload_End"
     ReloadEndEmptyAnim="Reload_End_Empty"
     ReloadAnimRate=1.0
     WeaponReloadAnim=Reload_Shotgun         // 3rd person
     bHoldToReload=True

     Idle1="Fidgit1"
     Idle2="Fidgit1"
     FireModeClass(0)=Class'KFDA2Weapons.da_LK2Fire'
     FireModeClass(1)=Class'KFMod.NoFire'
     //SelectSound=Sound'DA2_WeaponSounds.Reload.LK2_Reload_2'
     SelectSoundRef="KF_M4ShotgunSnd.WEP_Benelli_Foley_Select"
     AIRating=0.800000
     DisplayFOV=60.000000
     InventoryGroup=3
     BobDamping=6.000000
     AttachmentClass=Class'KFDA2Weapons.da_LK2Attachment'
     ItemName="LK2 AutoShotgun"
     MeshRef="KF_DA2_Weapons.KF_LK2_1st"
     Mesh=SkeletalMesh'KF_DA2_Weapons.KF_LK2_1st'
     TweenTime=0.150000
     SelectAnim="Ready"
     BringUpTime=1.0
     bHasAimingMode=True
     IdleAnim="Idle"
     IdleAimAnim="Idle_Iron"
     PutDownAnim="PutDown"
     Priority=10
     Skins(0)=Shader'KF_DA2Weapons.Skins.LK2_Final'
     Skins(1)=Shader'KF_DA2Weapons.Skins.LK2_Shell_Final'
     SleeveNum=2
     FlashBoneName="Muzzle"
         
     StandardDisplayFOV=65.0
     PlayerIronSightFOV=70 // Fov of the World in ADS
     ZoomedDisplayFOV=40 // Fov of the GUN in ADS
          
     Weight=5.0
     bModeZeroCanDryFire=True
     Description="LK2 AutoShotgun hold the trigger to keep the pellets coming."
     GroupOffset=2
     PickupClass=Class'KFDA2Weapons.da_LK2Pickup'
     PlayerViewOffset=(X=5.000000,Y=10.000000,Z=-4.000000)
     IconCoords=(X1=169,Y1=172,X2=245,Y2=208)
         
     HudImage=texture'KF_DA2Weapons.Icons.LK2_Unselect'
     SelectedHudImage=texture'KF_DA2Weapons.Icons.LK2_Select'
     TraderInfoTexture=texture'KF_DA2Weapons.Icons.LK2_Trader'
     HudImageRef="KF_DA2Weapons.Icons.LK2_Unselect"
     SelectedHudImageRef="KF_DA2Weapons.Icons.LK2_Select"
}
