"use client";

import { useEffect, useRef, useState } from "react";
import { Check, ChevronRight, Clock3, Compass, Disc3, Download, FileAudio, Globe, Heart, Home, Library, ListMusic, MoreHorizontal, Music2, Radio, Search, SlidersHorizontal, UserRound } from "lucide-react";
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import type { AppView } from "@/features/music/lib/app-route";

const LIBRARY_ITEMS = [
  { view: "Favorite Songs", label: "Favorite songs", icon: Heart },
  { view: "Playlists", label: "Playlists", icon: ListMusic },
  { view: "Downloads", label: "Downloads", icon: Download },
  { view: "Recently Played", label: "Recently played", icon: Clock3 },
  { view: "Local Files", label: "Local files", icon: FileAudio },
] as const;

const MORE_ITEMS = [
  { view: "Songs", label: "Songs", icon: Music2 },
  { view: "Albums", label: "Albums", icon: Disc3 },
  { view: "Artists", label: "Artists", icon: UserRound },
  { view: "Radio", label: "Radio", icon: Radio },
  { view: "Community playlists", label: "Community playlists", icon: Globe },
  { view: "Profile", label: "Listening profile", icon: Compass },
  { view: "Studio", label: "Studio & Founder Pass", icon: SlidersHorizontal },
] as const;

type Props = {
  activeView: AppView | null;
  searchActive: boolean;
  inPlaylist: boolean;
  darkMode: boolean;
  networkOnline: boolean;
  isStandalone: boolean;
  isIos: boolean;
  onNavigate: (view: AppView) => void;
  onSearch: () => void;
  onInstall: () => void;
};

export function StudioMobileNavigation({ activeView, searchActive, inPlaylist, darkMode, networkOnline, isStandalone, isIos, onNavigate, onSearch, onInstall }: Props) {
  const [section, setSection] = useState<"library" | "more">("library");
  const [open, setOpen] = useState(false);
  const opener = useRef<HTMLButtonElement | null>(null);
  const currentView = activeView === "Library" ? inPlaylist ? "Playlists" : "Favorite Songs" : activeView === "Listener profile" ? "Community playlists" : activeView;
  const items = section === "library" ? LIBRARY_ITEMS : MORE_ITEMS;
  const libraryActive = LIBRARY_ITEMS.some((item) => item.view === currentView);
  const moreActive = MORE_ITEMS.some((item) => item.view === currentView);
  useEffect(() => {
    if (!open) return;
    const desktop = window.matchMedia("(min-width: 64rem)");
    const closeOnDesktop = (event: MediaQueryListEvent) => {
      if (event.matches) setOpen(false);
    };
    desktop.addEventListener("change", closeOnDesktop);
    return () => desktop.removeEventListener("change", closeOnDesktop);
  }, [open]);

  return <>
    <nav aria-label="Mobile navigation" className="studio-mobile-nav lg:hidden">
      <button type="button" onClick={() => onNavigate("Browse")} aria-current={!searchActive && currentView === "Browse" ? "page" : undefined}>
        <Home size={18} aria-hidden="true" /><span>Home</span>
      </button>
      <button type="button" onClick={onSearch} aria-current={searchActive ? "true" : undefined}>
        <Search size={18} aria-hidden="true" /><span>Search</span>
      </button>
      <button type="button" aria-haspopup="dialog" aria-expanded={open && section === "library"} aria-current={!searchActive && libraryActive ? "true" : undefined}
        onClick={(event) => { opener.current = event.currentTarget; setSection("library"); setOpen(true); }}>
        <Library size={18} aria-hidden="true" /><span>Library</span>
      </button>
      <button type="button" aria-haspopup="dialog" aria-expanded={open && section === "more"} aria-current={!searchActive && moreActive ? "true" : undefined}
        onClick={(event) => { opener.current = event.currentTarget; setSection("more"); setOpen(true); }}>
        <MoreHorizontal size={18} aria-hidden="true" /><span>More</span>
      </button>
    </nav>

    <Sheet open={open} onOpenChange={setOpen}>
      <SheetContent side="bottom" className={`mobile-more-sheet gap-0 shadow-none${darkMode ? "" : " is-light"}`}
        onCloseAutoFocus={(event) => {
          if (!opener.current?.isConnected || opener.current.getClientRects().length === 0) return;
          event.preventDefault();
          opener.current.focus();
        }}>
        <SheetHeader className="mobile-more-header">
          <SheetTitle>{section === "library" ? "Your library" : "More in Luma"}</SheetTitle>
          <SheetDescription className={section === "library" && !networkOnline ? undefined : "sr-only"}>
            {section === "library" && !networkOnline ? "Downloads and local files can play offline." : "Choose a section to open."}
          </SheetDescription>
        </SheetHeader>
        <nav aria-label={section === "library" ? "Library sections" : "More sections"} className="mobile-more-links luma-scroll">
          {items.map(({ view, label, icon: Icon }) => {
            const selected = !searchActive && currentView === view;
            return <button key={view} type="button" aria-current={selected ? "page" : undefined} onClick={() => { setOpen(false); onNavigate(view); }}>
              <Icon size={18} aria-hidden="true" /><span>{label}</span>
              {selected ? <Check size={16} aria-hidden="true" /> : <ChevronRight size={16} aria-hidden="true" />}
            </button>;
          })}
          {section === "more" && !isStandalone && <button type="button" onClick={() => { opener.current = null; setOpen(false); onInstall(); }}>
            <Download size={18} aria-hidden="true" /><span>{isIos ? "Install on iPhone" : "Install app"}</span><ChevronRight size={16} aria-hidden="true" />
          </button>}
        </nav>
      </SheetContent>
    </Sheet>
  </>;
}
