/** The toolbar icon's count of the page's saved logins: empty (no badge) for none, "99+" past 99. */
export const badgeText = (count: number): string => (count <= 0 ? '' : count > 99 ? '99+' : String(count));

/** The app icon's red (the shield's darker end), with white digits. */
export const BADGE_COLOR = '#C9262D';
