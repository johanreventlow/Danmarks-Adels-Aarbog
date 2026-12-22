import React from "react";
import ReactDOM from "react-dom/client";
import Folgesvend from "./Folgesvend";
import { navigate, usePath } from "./router";
import { ErrorBoundary } from "./components/ErrorBoundary";
import { forhaandsHentForsideData } from "./data/forside/klient";
import { startMaaling, stopMaaling } from "./maaling";
import "./fonts";
import "./base.css";

// Forsidens færdigpakkede fil hentes fra første øjeblik på sider med feedet, ikke først efter hele modellen (#607 pkt 2).
forhaandsHentForsideData(window.location.pathname, window.location.search);
startMaaling();

// Redaktørbordet lazy-loades: det hentes kun på /redaktion og ligger ikke i læsernes hoved-bundle.
const Redaktion = React.lazy(() => import("./Redaktion"));

// Path-route: alt under /redaktion er redaktørbordet; ellers publikums-følgesvenden.
function Root() {
  const path = usePath();
  // Engangs-migrering af gamle hash-baserede bogmærker (#redaktion) fra før path-routing.
  React.useEffect(() => {
    if (window.location.hash.startsWith("#redaktion")) {
      navigate("/redaktion", { replace: true });
    }
  }, []);
  const iRedaktionen = path.startsWith("/redaktion");
  React.useEffect(() => { if (iRedaktionen) stopMaaling(); }, [iRedaktionen]); // redaktionen måles aldrig (#622)
  if (!iRedaktionen) return <Folgesvend />;
  return (
    <React.Suspense fallback={<div role="status" style={{ padding: 24 }}>Indlæser redaktionen…</div>}>
      <Redaktion />
    </React.Suspense>
  );
}

ReactDOM.createRoot(document.getElementById("root")!).render(
  <React.StrictMode>
    <ErrorBoundary>
      <Root />
    </ErrorBoundary>
  </React.StrictMode>,
);
