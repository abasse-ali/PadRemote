"""Double-cliquez sur ce fichier pour lancer PadRemote en arrière-plan, sans aucune fenêtre.

Une notification confirme le lancement ; l'icône PadRemote apparaît près de l'horloge
(clic droit : état, code PIN, journal, Quitter).
"""
import runpy
import sys
from pathlib import Path

SERVER = Path(__file__).resolve().parent / "server"
sys.path.insert(0, str(SERVER))
sys.argv = [str(SERVER / "padremote.py")] + sys.argv[1:]
runpy.run_path(str(SERVER / "padremote.py"), run_name="__main__")
