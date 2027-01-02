import { configure } from '@testing-library/dom';
import { beforeEach, vi } from 'vitest';

// Den første tegning af en side kan tage mere end Testing Librarys standardgrænse på 1 sekund for findBy/waitFor,
// når maskinen er presset, og så fejler en rigtig test. --testTimeout ændrer ikke den grænse; den sættes her.
// testTimeout i vitest.config.ts er hævet tilsvarende, så opslaget når at fejle med sin egen besked først.
configure({ asyncUtilTimeout: 5000 });

// Fanens lager lever på tværs af testene i en fil, og øvetilstand og »Ret denne side« huskes i det (#552).
beforeEach(() => { if (typeof window !== 'undefined') window.sessionStorage.clear(); });

// maplibre-gl's top-level module code kalder window.URL.createObjectURL(...) ubetinget
// (Worker-bootstrapping) — jsdom implementerer ikke createObjectURL, så et almindeligt import
// af pakken crasher enhver test der transitivt importerer en fil med GeoMap.tsx. Mockes globalt;
// ingen test har brug for ægte WebGL-rendering (jsdom har ingen alligevel).
vi.mock('maplibre-gl', () => {
  class FakeMap {
    on() {}
    once() {}
    off() {}
    addSource() {}
    addLayer() {}
    getLayer() {
      return undefined;
    }
    setLayoutProperty() {}
    addControl() {}
    removeControl() {}
    addImage() {}
    hasImage() {
      return false;
    }
    getSource() {
      return { setData() {}, getClusterExpansionZoom: () => Promise.resolve(0) };
    }
    getCanvas() {
      return { style: {} };
    }
    getZoom() {
      return 6;
    }
    isStyleLoaded() {
      return false;
    }
    project() {
      return { x: 0, y: 0 };
    }
    easeTo() {}
    jumpTo() {}
    panBy() {}
    cameraForBounds() {
      return undefined;
    }
    setFilter() {}
    setLayerZoomRange() {}
    fitBounds() {}
    queryRenderedFeatures() {
      return [];
    }
    remove() {}
    scrollZoom = { disable() {} };
    dragPan = { disable() {} };
    dragRotate = { disable() {} };
    doubleClickZoom = { disable() {} };
    touchZoomRotate = { disable() {} };
  }
  class FakeNavigationControl {}
  class FakeScaleControl {}
  // Fuld skærm (kort spor 2): tests læser den senest oprettede for at se, hvilken container den fik.
  class FakeFullscreenControl {
    static sidste: FakeFullscreenControl | null = null;
    constructor(public options?: { container?: HTMLElement }) {
      FakeFullscreenControl.sidste = this;
    }
    on() {
      return this;
    }
  }
  // Hover-teksten på kortpunkter (kort spor 2).
  class FakePopup {
    setLngLat() {
      return this;
    }
    setText() {
      return this;
    }
    addTo() {
      return this;
    }
    remove() {
      return this;
    }
  }
  class FakeMarker {
    remove() {}
    setLngLat() {
      return this;
    }
    addTo() {
      return this;
    }
    setOffset() {
      return this;
    }
  }
  return { default: { Marker: FakeMarker, Map: FakeMap, NavigationControl: FakeNavigationControl, ScaleControl: FakeScaleControl, FullscreenControl: FakeFullscreenControl, Popup: FakePopup } };
});
