--!strict

export type ThumbnailUtils =
	"Asset"
	| "Avatar"
	| "AvatarHeadShot"
	| "BadgeIcon"
	| "BundleThumbnail"
	| "GameIcon"
	| "GamePass"
	| "GroupIcon"
	| "Outfit"

local ThumbnailUtils = {
	ASSET = "Asset",
	AVATAR = "Avatar",
	AVATAR_HEAD_SHOT = "AvatarHeadShot",
	BADGE = "BadgeIcon",
	BUNDLE = "BundleThumbnail",
	GAME_ICON = "GameIcon",
	GAME_PASS = "GamePass",
	GROUP_ICON = "GroupIcon",
	OUTFIT = "Outfit",
}

local RbxThumbUtils = {}

function RbxThumbUtils.getThumbnailUrl(
	thumbnailType: ThumbnailUtils,
	targetId: number,
	width: number,
	height: number
): string
	assert(type(thumbnailType) == "string", "Bad thumbnailType")
	assert(type(targetId) == "number", "Bad targetId")
	assert(type(width) == "number", "Bad width")
	assert(type(height) == "number", "Bad height")

	return string.format("rbxthumb://type=%s&id=%d&w=%d&h=%d", thumbnailType, targetId, width, height)
end

function RbxThumbUtils.avatarItemTypeToThumbnailType(avatarItemType: Enum.AvatarItemType): ThumbnailUtils
	if avatarItemType == Enum.AvatarItemType.Asset then
		return ThumbnailUtils.ASSET
	elseif avatarItemType == Enum.AvatarItemType.Bundle then
		return ThumbnailUtils.BUNDLE
	else
		error("Unknown avatarItemType")
	end
end

local function makeThumbnailGetter(thumbnailType: ThumbnailUtils, defaultWidth: number, defaultHeight: number)
	return function(targetId: number, width: number?, height: number?): string
		assert(type(targetId) == "number", "Bad targetId")
		local thumbnailWidth = width or defaultWidth
		local thumbnailHeight = height or defaultHeight
		return RbxThumbUtils.getThumbnailUrl(thumbnailType, targetId, thumbnailWidth, thumbnailHeight)
	end
end

RbxThumbUtils.getAssetThumbnailUrl = makeThumbnailGetter(ThumbnailUtils.ASSET, 150, 150)
RbxThumbUtils.getAvatarThumbnailUrl = makeThumbnailGetter(ThumbnailUtils.AVATAR, 150, 150)
RbxThumbUtils.getAvatarHeadShotThumbnailUrl = makeThumbnailGetter(ThumbnailUtils.AVATAR_HEAD_SHOT, 150, 150)
RbxThumbUtils.getBadgeIconThumbnailUrl = makeThumbnailGetter(ThumbnailUtils.BADGE, 150, 150)
RbxThumbUtils.getBundleThumbnailThumbnailUrl = makeThumbnailGetter(ThumbnailUtils.BUNDLE, 150, 150)
RbxThumbUtils.getGameIconThumbnailUrl = makeThumbnailGetter(ThumbnailUtils.GAME_ICON, 150, 150)
RbxThumbUtils.getGamePassThumbnailUrl = makeThumbnailGetter(ThumbnailUtils.GAME_PASS, 150, 150)
RbxThumbUtils.getGroupIconThumbnailUrl = makeThumbnailGetter(ThumbnailUtils.GROUP_ICON, 150, 150)
RbxThumbUtils.getOutfitThumbnailUrl = makeThumbnailGetter(ThumbnailUtils.OUTFIT, 150, 150)

return RbxThumbUtils
