const ROOM_SEPARATOR = ' · ';

export function buildingOnlyLabel(label: string | undefined): string {
  return label?.split(ROOM_SEPARATOR)[0]?.trim() ?? '';
}
