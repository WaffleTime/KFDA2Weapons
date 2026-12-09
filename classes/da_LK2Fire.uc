//-----------------------------------------------------------
//
//-----------------------------------------------------------
class da_LK2Fire extends KFShotgunFire;

var()           class<Emitter>  ShellEjectClass;            // class of the shell eject emitter
var()           Emitter         ShellEjectEmitter;          // The shell eject emitter
var()           name            ShellEjectBoneName;         // name of the shell eject bone
var             float           ModeRateMult;               // Fire rate multiplier from the selected fire mode (1 = normal)

simulated function bool AllowFire()
{
    local da_LK2Shotgun SG;

    SG = da_LK2Shotgun(Weapon);
    if (SG == none)
        return false;

    if (KFPawn(Instigator).SecondaryItem != none)
        return false;

    if (KFPawn(Instigator).bThrowingNade)
        return false;

    // Nothing to shoot (retail handles the dry-fire click via bModeZeroCanDryFire)
    if (SG.MagAmmoRemaining < 1)
        return false;

    // Instant fire mid-reload / during the normal End anim; the chamber anim still blocks
    if (SG.bIsReloading && !SG.InterruptForFire())
        return false;

    return Super(WeaponFire).AllowFire();
}

simulated function InitEffects()
{
    super.InitEffects();

    // don't even spawn on server
    if ( (Level.NetMode == NM_DedicatedServer) || (AIController(Instigator.Controller) != None) )
		return;
    if ( (ShellEjectClass != None) && ((ShellEjectEmitter == None) || ShellEjectEmitter.bDeleteMe) )
    {
        ShellEjectEmitter = Weapon.Spawn(ShellEjectClass);
        Weapon.AttachToBone(ShellEjectEmitter, ShellEjectBoneName);
    }
    if ( FlashEmitter != None )
		Weapon.AttachToBone(FlashEmitter, 'Muzzle');
}

function DrawMuzzleFlash(Canvas Canvas)
{
    super.DrawMuzzleFlash(Canvas);
    // Draw shell ejects
    if (ShellEjectEmitter != None )
    {
        Canvas.DrawActor( ShellEjectEmitter, false, false, Weapon.DisplayFOV );
    }
}

function FlashMuzzleFlash()
{
    super.FlashMuzzleFlash();

    if (ShellEjectEmitter != None)
    {
        ShellEjectEmitter.Trigger(Weapon, Instigator);
    }
}

simulated function DestroyEffects()
{
    super.DestroyEffects();

    if (ShellEjectEmitter != None)
        ShellEjectEmitter.Destroy();
}

event ModeDoFire()
{
	local float Rec;

	if (!AllowFire())
		return;

	Spread = Default.Spread;

	Rec = GetFireSpeed();
	FireRate = default.FireRate/Rec;
	FireAnimRate = default.FireAnimRate*Rec;
	Rec = 1;
		ModeRateMult = 1.0;

	if ( KFPlayerReplicationInfo(Instigator.PlayerReplicationInfo) != none && KFPlayerReplicationInfo(Instigator.PlayerReplicationInfo).ClientVeteranSkill != none )
	{
		Spread *= KFPlayerReplicationInfo(Instigator.PlayerReplicationInfo).ClientVeteranSkill.Static.ModifyRecoilSpread(KFPlayerReplicationInfo(Instigator.PlayerReplicationInfo), self, Rec);
	}

	// if wide spread is on give us some additional spread
    if( da_LK2Shotgun(Weapon) != none && da_LK2Shotgun(Weapon).bWideSpread )
	{
	     Spread *= 1.0;
	     maxVerticalRecoilAngle=1000;
          FireRate *= 0.5;
          ModeRateMult = 0.5;
          bWaitForRelease=True;
          RecoilRate=0.10;
	}
    else
    {
          bWaitForRelease=False;
          maxVerticalRecoilAngle=600;
          RecoilRate=0.10;
    }

	if( !bFiringDoesntAffectMovement )
	{
		if (FireRate > 0.25)
		{
			Instigator.Velocity.x *= 0.1;
			Instigator.Velocity.y *= 0.1;
		}
		else
		{
			Instigator.Velocity.x *= 0.5;
			Instigator.Velocity.y *= 0.5;
		}
	}

	super(BaseProjectileFire).ModeDoFire();

    // client
    if (Instigator.IsLocallyControlled())
    {
        HandleRecoil(Rec);
    }
}

// Same as retail KFShotgunFire.HandleRecoil, except for the last line. Retail scales the recoil time by
// default.FireRate/FireRate, and the fire mode's FireRate multiplier is part of that ratio, so a faster
// mode stretched RecoilRate (twice as long at x0.5). Dividing the mode multiplier back out keeps
// RecoilRate as written for both modes while still honouring perk fire-speed scaling.
simulated function HandleRecoil(float Rec)
{
    local rotator NewRecoilRotation;
    local KFPlayerController KFPC;
    local KFPawn KFPwn;
    local vector AdjustedVelocity;
    local float AdjustedSpeed;

    if( Instigator != none )
    {
        KFPC = KFPlayerController(Instigator.Controller);
        KFPwn = KFPawn(Instigator);
    }

    if( KFPC == none || KFPwn == none )
        return;

    if( !KFPC.bFreeCamera )
    {
        if( Weapon.GetFireMode(0).bIsFiring )
        {
            NewRecoilRotation.Pitch = RandRange( maxVerticalRecoilAngle * 0.5, maxVerticalRecoilAngle );
            NewRecoilRotation.Yaw = RandRange( maxHorizontalRecoilAngle * 0.5, maxHorizontalRecoilAngle );

            if( Rand( 2 ) == 1 )
                NewRecoilRotation.Yaw *= -1;

            if( Weapon.Owner != none && Weapon.Owner.Physics == PHYS_Falling &&
                Weapon.Owner.PhysicsVolume.Gravity.Z > class'PhysicsVolume'.default.Gravity.Z )
            {
                AdjustedVelocity = Weapon.Owner.Velocity;
                // Ignore Z velocity in low grav so we don't get massive recoil
                AdjustedVelocity.Z = 0;
                AdjustedSpeed = VSize(AdjustedVelocity);

                // Reduce the falling recoil in low grav
                NewRecoilRotation.Pitch += (AdjustedSpeed * 3 * 0.5);
                NewRecoilRotation.Yaw += (AdjustedSpeed * 3 * 0.5);
            }
            else
            {
                NewRecoilRotation.Pitch += (VSize(Weapon.Owner.Velocity) * 3);
                NewRecoilRotation.Yaw += (VSize(Weapon.Owner.Velocity) * 3);
            }

            NewRecoilRotation.Pitch += (Instigator.HealthMax / Instigator.Health * 5);
            NewRecoilRotation.Yaw += (Instigator.HealthMax / Instigator.Health * 5);
            NewRecoilRotation *= Rec;

            // Retail: RecoilRate * (default.FireRate / FireRate). Remove the mode multiplier from FireRate first.
            KFPC.SetRecoil(NewRecoilRotation, RecoilRate * (default.FireRate / (FireRate / ModeRateMult)));
        }
    }
}

defaultproperties
{
     ShellEjectClass=Class'KFDA2Weapons.da_ShellEjectShotty'
     ShellEjectBoneName="Shell_Ejector"
     ProjPerFire=6
     ProjSpawnOffset=(X=25.000000,Y=5.000000,Z=-6.000000)
     bWaitForRelease=False
     TransientSoundVolume=2.650000
     TransientSoundRadius=350.000000
     FireSound=Sound'DA2_WeaponSounds.Gunshots.LK2_Fire'
     StereoFireSoundRef="DA2_WeaponSounds.Gunshots.LK2_Fire"
     FireRate=0.450000
     AmmoClass=Class'KFDA2Weapons.da_LK2Ammo'
     AmmoPerFire=1
     ShakeRotMag=(X=50.000000,Y=50.000000,Z=250.000000)
     ShakeRotRate=(X=12500.000000,Y=12500.000000,Z=12500.000000)
     ShakeRotTime=3.000000
     ShakeOffsetMag=(X=-16.000000,Y=2.000000,Z=6.000000)
     ShakeOffsetRate=(X=1000.000000,Y=1000.000000,Z=1000.000000)
     ShakeOffsetTime=1.250000
     ProjectileClass=Class'KFDA2Weapons.da_proj_Shotgun'
     BotRefireRate=0.980000
     FlashEmitterClass=Class'ROEffects.MuzzleFlash1stSTG'
     aimerror=1.000000
     Spread=900.000000
     SpreadStyle=SS_Random

     FireAnim="Fire"
     FireAnimRate=1.0
     NoAmmoSound=Sound'KF_9MMSnd.9mm_DryFire'
     
     bRandomPitchFireSound=false
     FireAimedAnim="Fire"
     bPawnRapidFireAnim=True
     bAttachSmokeEmitter=True
     RecoilRate=0.10
     maxVerticalRecoilAngle=600
     maxHorizontalRecoilAngle=500
     TweenTime=0.025
     bFiringDoesntAffectMovement=true
     RecoilVelocityScale=0.5
     ModeRateMult=1.0
}