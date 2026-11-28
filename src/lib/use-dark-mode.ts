"use client";

import { useSyncExternalStore } from "react";

const THEME_CHANGE_EVENT = "elite-gamma-theme-change";
const SIDEBAR_CHANGE_EVENT = "elite-gamma-sidebar-change";
let darkModeSnapshot: boolean | null = null;
let collapsedSnapshot: boolean | null = null;

function subscribe(onStoreChange: () => void) {
  const handleThemeChange = (event: Event) => {
    const detail = (event as CustomEvent<{ darkMode?: boolean }>).detail;
    darkModeSnapshot =
      typeof detail?.darkMode === "boolean"
        ? detail.darkMode
        : window.localStorage.getItem("elite-gamma-theme") === "dark";
    onStoreChange();
  };

  window.addEventListener(THEME_CHANGE_EVENT, handleThemeChange);
  return () => window.removeEventListener(THEME_CHANGE_EVENT, handleThemeChange);
}

function getSnapshot() {
  if (darkModeSnapshot === null) {
    darkModeSnapshot = window.localStorage.getItem("elite-gamma-theme") === "dark";
  }
  return darkModeSnapshot;
}

function getServerSnapshot() {
  return false;
}

export function useDarkMode() {
  return useSyncExternalStore(subscribe, getSnapshot, getServerSnapshot);
}

export function updateDarkMode(value: boolean) {
  window.localStorage.setItem("elite-gamma-theme", value ? "dark" : "light");
  darkModeSnapshot = value;
  window.dispatchEvent(new CustomEvent(THEME_CHANGE_EVENT, { detail: { darkMode: value } }));
}

function subscribeSidebar(onStoreChange: () => void) {
  window.addEventListener(SIDEBAR_CHANGE_EVENT, onStoreChange);
  return () => window.removeEventListener(SIDEBAR_CHANGE_EVENT, onStoreChange);
}

function getSidebarSnapshot() {
  if (collapsedSnapshot === null) {
    collapsedSnapshot = window.localStorage.getItem("elite-gamma-sidebar-collapsed") === "true";
  }
  return collapsedSnapshot;
}

export function useSidebarCollapsed() {
  return useSyncExternalStore(subscribeSidebar, getSidebarSnapshot, () => false);
}

export function updateSidebarCollapsed(value: boolean) {
  window.localStorage.setItem("elite-gamma-sidebar-collapsed", String(value));
  collapsedSnapshot = value;
  window.dispatchEvent(new Event(SIDEBAR_CHANGE_EVENT));
}
