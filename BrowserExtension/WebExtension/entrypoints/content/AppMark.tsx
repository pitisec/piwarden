/**
 * The app icon's mark without its tile: the red shield with the keyhole (Design/AppIcon/AppIcon.svg). Small, so it can
 * sit just outside a field without covering the value.
 */
export const AppMark = (props: { size: number }) => (
  <svg viewBox="66 66 381 381" width={props.size} height={props.size} aria-hidden="true">
    <defs>
      <linearGradient id="pw-shield" x1="0" y1="76.5" x2="0" y2="436.7" gradientUnits="userSpaceOnUse">
        <stop offset="0" stop-color="#EC4A45" />
        <stop offset="1" stop-color="#C9262D" />
      </linearGradient>
    </defs>
    <path
      d="M390.9,76.5H122.1c-15.4,0-15.4,15.4-15.4,15.4v179.9c0,96.3,138.1,164.4,149.9,164.4s149.9-68.1,149.9-164.4V92c0-15.4-15.4-15.4-15.4-15.4ZM255.8,276.9c-18.6,0-33.9-15.3-33.9-33.9s15.3-33,33.9-33,33.9,14.3,33.9,33-14.8,33.9-33.9,33.9ZM361.9,271.8c-.9,49.1-62.7,90.8-105.4,116.3v-73.1c39.3-.4,71-32.2,71-72.1s-31.6-71.2-71-71.6v-50.3h105.4v150.8Z"
      fill="url(#pw-shield)"
    />
  </svg>
);
