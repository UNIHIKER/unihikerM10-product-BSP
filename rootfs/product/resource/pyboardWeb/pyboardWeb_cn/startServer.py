import waitress

import app
waitress.serve(app.app, port=80)